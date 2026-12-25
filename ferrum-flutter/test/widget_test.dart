import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/shelf_carousel.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';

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

      final controller = FerrumController(rustReady: false);
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      // The rail is collapsed by default; expanding it lists the library.
      expect(controller.sidebarExpanded, isFalse);
      expect(find.text('Trang chủ'), findsOneWidget);
      expect(find.text('Tìm kiếm'), findsOneWidget);
      expect(find.text('Kho nhạc'), findsOneWidget);
      expect(find.text('Spy Jam'), findsOneWidget);
      controller.toggleSidebar();
      await tester.pumpAndSettle();
      expect(find.text('Album của bạn'), findsOneWidget);
      expect(find.text('Nhạc trên máy'), findsOneWidget);
      expect(find.text('Spytify Artist'), findsOneWidget);
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('SoundCloud'), findsOneWidget);
      expect(find.text('Audius'), findsOneWidget);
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

      await tester.tap(find.text('Artist 01').first);
      await tester.pumpAndSettle();
      expect(find.text('ALBUM MIX'), findsOneWidget);
      expect(find.text('Thêm vào Album'), findsOneWidget);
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
        300.0,
        scrollable: homeScroll,
      );
      expect(find.text('Đang thịnh hành'), findsOneWidget);

      // Remote modal from the top bar.
      await tester.tap(find.text('Remote'));
      await tester.pumpAndSettle();
      expect(find.text('Chế độ Remote'), findsOneWidget);
      expect(find.text('Bật chế độ Remote'), findsOneWidget);
      await tester.tap(find.text('Bật chế độ Remote'));
      await tester.pumpAndSettle();
      expect(controller.remoteRunning, isTrue);
      expect(find.text('SPY-7492'), findsOneWidget);
      expect(find.textContaining('Đang chạy LAN'), findsOneWidget);
      await tester.tap(find.text('Ngắt kết nối'));
      await tester.pumpAndSettle();
      expect(controller.remoteRunning, isFalse);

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
      expect(find.text('Equalizer 10 dải & Hẹn giờ tắt'), findsOneWidget);
      await tester.tap(find.text('3s'));
      await tester.pumpAndSettle();
      expect(controller.crossfadeSecs, 3);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();
      // Pin icon toggles floating Mini Player; Theater icon removed.
      expect(find.byTooltip('Ghim Mini Player nổi'), findsOneWidget);
      expect(find.byTooltip('Thu gọn Mini Player'), findsNothing);
      expect(find.byTooltip('Chế độ Rạp hát (Theater)'), findsNothing);
      await tester.tap(find.byTooltip('Thu nhỏ thanh phát nhạc'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa phát bài hát'), findsOneWidget);

      // The collapsed rail keeps every library page behind one menu.
      await tester.tap(find.text('Kho nhạc'));
      await tester.pumpAndSettle();
      expect(find.text('SoundCloud'), findsOneWidget);
      await tester.tap(find.text('Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bài hát yêu thích'), findsOneWidget);
      // v1.5.8 visualizer style cycles (bars -> dots -> ribbon -> bars).
      expect(controller.visualizerStyle, 'bars');
      await tester.tap(find.byTooltip('Đổi kiểu sóng âm'));
      await tester.pumpAndSettle();
      expect(controller.visualizerStyle, 'dots');
      await tester.tap(find.byTooltip('Đổi kiểu sóng âm'));
      await tester.pumpAndSettle();
      expect(controller.visualizerStyle, 'ribbon');
      await tester.tap(find.byTooltip('Đổi kiểu sóng âm'));
      await tester.pumpAndSettle();
      expect(controller.visualizerStyle, 'bars');
      await tester.tap(find.byTooltip('Mở rộng menu'));
      await tester.pumpAndSettle();

      // Navigate to Spytify Artist catalog (0 seeded items; register from scratch).
      await tester.tap(find.text('Spytify Artist'));
      await tester.pumpAndSettle();
      expect(find.text('0 nghệ sĩ · 0 album · 0 bài'), findsOneWidget);
      expect(
        find.textContaining('Chưa có nghệ sĩ nào đăng ký trên Spytify Artist'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Đăng ký ngay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng ký ngay'));
      await tester.pumpAndSettle();
      expect(find.text('Hồ sơ Artist'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(find.text('Hồ sơ Artist'), findsNothing);

      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();
      expect(find.text('Nghe nhạc YouTube'), findsOneWidget);
      expect(find.text('Die With A Smile'), findsOneWidget);
      await tester.tap(find.text('Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bài hát yêu thích'), findsOneWidget);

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

      await tester.tap(find.byTooltip('Hàng chờ phát'));
      await tester.pumpAndSettle();
      expect(find.text('Hàng đợi & Smart DJ'), findsOneWidget);
      expect(find.text('SMART DJ GỢI Ý BÀI TIẾP THEO'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Karaoke & Lời bài hát đồng bộ'));
      await tester.pumpAndSettle();
      expect(find.text('KARAOKE'), findsOneWidget);
      expect(find.text('TÁCH GIỌNG CA SĨ'), findsOneWidget);
      expect(controller.karaokeOpen, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.karaokeOpen, isFalse);

      await tester.tap(
        find.byTooltip('Phát chế độ Rạp hát (3 chế độ phóng to)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mini Theatre'), findsNothing);
      expect(find.text('Nhỏ'), findsNothing);
      expect(find.text('Lớn'), findsNothing);
      expect(controller.miniTheatreSize, MiniTheatreSize.small);
      await tester.tap(find.byTooltip('Phóng to / Thu nhỏ (3 chế độ)'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.medium);
      await tester.tap(find.byTooltip('Phóng to / Thu nhỏ (3 chế độ)'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.fullscreen);
      await tester.tap(find.byTooltip('Phóng to / Thu nhỏ (3 chế độ)'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.small);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();
      expect(controller.miniTheatreOpen, isFalse);

      await tester.tap(
        find.byTooltip('Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Equalizer 10 dải & Hẹn giờ tắt'), findsOneWidget);
      await tester.tap(find.text('Vocal Cut (Karaoke)'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.vocalCut, isTrue);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      // Albums page (Album của bạn) with reference empty state and create flow.
      await tester.tap(find.text('Album của bạn'));
      await tester.pumpAndSettle();
      expect(find.text('Album Của Bạn'), findsOneWidget);
      expect(find.text('Chưa có album nào'), findsOneWidget);
      await tester.tap(find.text('Tạo Album mới'));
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
      await tester.tap(find.text('Tạo Album'));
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
      expect(find.text('Tạo Server Spy Jam'), findsWidgets);
      expect(find.text('Bước 1/3'), findsOneWidget);
      expect(find.text('Cyber Lounge'), findsOneWidget);
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.text('Bước 2/3'), findsOneWidget);
      expect(find.text('Logo / Biểu tượng Máy Chủ'), findsOneWidget);
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.text('Bước 3/3'), findsOneWidget);
      expect(find.text('Xem trước máy chủ'), findsOneWidget);
      await tester.tap(find.text('Tạo máy chủ'));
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
      expect(find.text('Tổng quan máy chủ'), findsOneWidget);
      expect(find.textContaining('Cài đặt máy chủ:'), findsOneWidget);
      await tester.tap(find.text('Thành viên & Bot').first);
      await tester.pumpAndSettle();
      expect(find.text('ON-DEMAND DJ'), findsWidgets);
      await tester.tap(find.text('Tag & Sở thích').first);
      await tester.pumpAndSettle();
      expect(find.text('🎵 Yêu Âm Nhạc'), findsOneWidget);
      await tester.tap(find.text('Mời bạn bè').first);
      await tester.pumpAndSettle();
      expect(find.text('Sao chép link'), findsOneWidget);
      await tester.tap(find.text('Vùng nguy hiểm').first);
      await tester.pumpAndSettle();
      expect(find.text('Xóa máy chủ vĩnh viễn'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Thêm kênh chat mới'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'nhạc-đêm',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo'));
      await tester.pumpAndSettle();
      expect(find.text('nhạc-đêm'), findsWidgets);

      await tester.tap(find.byTooltip('Đính kèm & Chia sẻ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chia sẻ Album'));
      await tester.pumpAndSettle();
      expect(find.text('Chọn Album để chia sẻ'), findsOneWidget);
      await tester.tap(find.text('Midnight Drive'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Midnight Drive (0 bài)'), findsOneWidget);

      await tester.tap(find.text('Phòng thoại chung'));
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

      // Settings via the top-bar menu.
      controller.setSection(NavSection.settings);
      await tester.pumpAndSettle();
      expect(find.text('Hồ sơ & giao diện'), findsWidgets);

      final settingsScroll = find
          .descendant(
            of: find.byKey(const ValueKey('settings-list')),
            matching: find.byType(Scrollable),
          )
          .first;

      await tester.tap(find.text('Trạng thái tài khoản').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa đăng nhập Spytify Cloud'),
        findsOneWidget,
      );
      expect(find.text('Cơ sở dữ liệu nội bộ SQLite'), findsOneWidget);

      await tester.tap(find.text('Phát nhạc & Âm thanh').first);
      await tester.pumpAndSettle();
      expect(find.text('Âm lượng phát nhạc chính (Master)'), findsOneWidget);
      expect(find.text('Chuyển bài chéo (Crossfade)'), findsOneWidget);
      await tester.ensureVisible(find.text('5s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5s'));
      await tester.pumpAndSettle();
      expect(controller.crossfadeSecs, 5);

      await tester.tap(find.text('Đồng bộ đám mây & sao lưu').first);
      await tester.pumpAndSettle();
      expect(find.text('Đồng bộ đám mây & Sao lưu'), findsOneWidget);
      expect(
        find.text('Sao lưu & Khôi phục dữ liệu (Local Vault)'),
        findsOneWidget,
      );

      await tester.tap(find.text('Hỗ trợ & Liên hệ').first);
      await tester.pumpAndSettle();
      expect(find.text('spytifycorp@gmail.com'), findsOneWidget);
      expect(find.textContaining('spytify.stream'), findsWidgets);

      await tester.tap(find.text('Hệ thống & cập nhật').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Khởi động cùng Windows'),
        300.0,
        scrollable: settingsScroll,
      );
      expect(find.text('Khởi động cùng Windows'), findsOneWidget);
      expect(find.text('Chạy ngầm ở khay hệ thống'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Sửa & Cài lại'),
        300.0,
        scrollable: settingsScroll,
      );
      await tester.ensureVisible(find.text('Sửa & Cài lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sửa & Cài lại'));
      await tester.pumpAndSettle();
      expect(find.textContaining('v1.5.8'), findsWidgets);

      await tester.tap(find.text('Lịch sử & thống kê').first);
      await tester.pumpAndSettle();
      expect(find.text('Tổng lượt nghe'), findsOneWidget);
      expect(find.text('Bài hát phát gần đây (30 bài)'), findsOneWidget);
      await tester.ensureVisible(find.text('Spytify Recap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spytify Recap'));
      await tester.pumpAndSettle();
      expect(find.text('Spytify Recap & Thống kê'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Thông tin tài khoản').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Đăng nhập / Đăng ký'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng nhập / Đăng ký'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Spy Jam'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Kích hoạt 2FA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kích hoạt 2FA'));
      await tester.pumpAndSettle();
      expect(controller.totpSecret, isNotNull);

      await tester.tap(find.text('Ngôn ngữ').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('English (US)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English (US)'));
      await tester.pumpAndSettle();
      expect(controller.locale, 'en');
      expect(find.text('Language'), findsOneWidget);

      await tester.tap(find.text('Hồ sơ & giao diện').first);
      await tester.pumpAndSettle();
      expect(find.text('Đổi ảnh bìa (3:1)'), findsOneWidget);
      await tester.ensureVisible(find.text('White'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('White'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, SpyThemeMode.light);
      expect(controller.palette.canvas, const Color(0xFFFFFFFF));

      await tester.tap(find.text('Black'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, SpyThemeMode.dark);
      expect(controller.palette.canvas, const Color(0xFF000000));

      await tester.tap(find.text('Ngôn ngữ').first);
      await tester.pumpAndSettle();
      expect(find.text('Ngôn ngữ hiển thị'), findsOneWidget);
      await tester.tap(find.text('Hồ sơ & giao diện').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Christmas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Christmas'));
      await tester.pump();
      expect(controller.themeMode, SpyThemeMode.christmas);
      expect(controller.palette.isChristmas, isTrue);
      expect(find.text('Sắc thái Noel:'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.christmasLight);
      await tester.pump();
      expect(controller.themeMode, SpyThemeMode.christmasLight);
      expect(find.text('Sắc thái Noel:'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.light);
      controller.setSection(NavSection.search);
      await tester.pumpAndSettle();
      expect(controller.palette.isLight, isTrue);
      expect(find.text('Trên máy'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.dark);
      await tester.pump();
      controller.toggleFloatingMiniPlayer().ignore();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mở rộng cửa sổ'), findsOneWidget);
      controller.toggleFloatingMiniPlayer().ignore();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mở rộng cửa sổ'), findsNothing);
    },
  );

  testWidgets(
    'Extra modals: Download Options, Onboarding 12 steps, Bot Customizer, Invite Chat/Voice, Forgot Password',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = FerrumController(rustReady: false);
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
      expect(find.text('Tùy chọn tải xuống'), findsOneWidget);
      expect(find.text('Chỉ tải nhạc'), findsOneWidget);
      expect(find.text('Tải kèm Video (MP4)'), findsOneWidget);
      await tester.tap(find.text('Tải kèm Video (MP4)'));
      await tester.pump();
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('720p'), findsOneWidget);
      expect(find.text('480p'), findsOneWidget);
      await tester.tap(find.text('720p'));
      await tester.pump();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(find.text('Tùy chọn tải xuống'), findsNothing);

      // 2. 12-Step Onboarding modal
      showOnboardingModal(rootCtx, controller);
      await tester.pumpAndSettle();
      expect(find.textContaining('Bước 1/12'), findsOneWidget);
      await tester.tap(find.text('Tiếp theo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Bước 2/12'), findsOneWidget);
      await tester.tap(find.text('Bỏ qua'));
      await tester.pumpAndSettle();

      // 3. Bot Customizer dialog
      showBotCustomizerDialog(rootCtx, controller, controller.palette);
      await tester.pumpAndSettle();
      expect(find.text('Tạo / Tùy biến Bot'), findsOneWidget);
      await tester.tap(find.text('Lưu cấu hình Bot'));
      await tester.pumpAndSettle();
      expect(find.text('Tạo / Tùy biến Bot'), findsNothing);

      // 4. SpyJam Invite Chat & Voice dialogs
      showSpyJamInviteDialog(
        rootCtx,
        controller,
        controller.palette,
        isVoice: false,
        channelName: 'chung',
      );
      await tester.pumpAndSettle();
      expect(find.text('Mời vào phòng chat'), findsOneWidget);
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
      expect(find.text('Mời vào phòng thoại'), findsOneWidget);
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
      showVoiceVideoSettingsDialog(rootCtx, controller, controller.palette);
      await tester.pumpAndSettle();
      expect(find.text('Cài đặt Thoại & Video'), findsOneWidget);
      expect(
        find.text('Kiểm tra Micro thực tế (Live VU Meter)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Xong'));
      await tester.pumpAndSettle();
      expect(find.text('Cài đặt Thoại & Video'), findsNothing);

      // 7. Member Profile popover
      showMemberProfileDialog(
        rootCtx,
        controller,
        controller.palette,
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

      final controller = FerrumController(rustReady: false);
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('Trang chủ'), findsOneWidget);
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

      controller.setThemeMode(SpyThemeMode.light);
      await tester.pumpAndSettle();
      expect(controller.palette.isLight, isTrue);
    },
  );
}
