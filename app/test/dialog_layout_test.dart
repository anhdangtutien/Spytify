import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/import_album_dialog.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/settings_dialogs.dart';
import 'package:spytify_ferrum/widgets/spyjam/screen_share_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/voice_video_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/create_server_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_settings_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_editor_dialog.dart';

typedef _Open = Future<void> Function(BuildContext, FerrumController);

void main() {
  setUpAll(() async {
    // Font thử nghiệm mặc định rộng hơn font thật nên phải nạp font của app.
    for (final (family, files) in [
      (kSpyTextFont, ['BeVietnamPro-Regular', 'BeVietnamPro-Bold']),
      (kSpyDisplayFont, ['Phudu-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  final dialogs = <String, _Open>{
    'create album': showCreateAlbumDialog,
    'add songs': (x, c) => showAddTracksToAlbumDialog(
      x,
      c,
      const AlbumSummary(
        id: 'a',
        name: 'Đêm',
        description: '',
        trackCount: 0,
        createdAt: 0,
      ),
    ),
    'import album': showImportAlbumDialog,
    'sign in': showAuthModal,
    'remote': showRemoteModal,
    'change password': showChangePasswordDialog,
    'create server': (x, c) => showCreateSpyJamServerDialog(x, c),
    'server settings': (x, c) =>
        showSpyJamServerSettingsDialog(x, c, serverId: 'a'),
    'voice settings': (x, c) => showVoiceVideoSettingsDialog(x, c),
    'screen share': (x, c) => showScreenSharePickerDialog(x, c),
    'edit profile': (x, c) => showSpyJamProfileEditorDialog(x, c),
    'equalizer': (x, c) => showEqualizerModal(x, c),
  };

  // Tai thỏ, Dynamic Island và thanh ngang dưới đáy của iPhone.
  for (final (size, top, bottom) in const [
    (Size(375, 667), 20.0, 0.0),
    (Size(375, 812), 50.0, 34.0),
    (Size(393, 852), 59.0, 34.0),
    (Size(440, 956), 62.0, 34.0),
  ]) {
    testWidgets('close buttons are reachable on a $size iPhone', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: top, bottom: bottom)
        ..viewPadding = FakeViewPadding(top: top, bottom: bottom);
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();
      controller.spyServers = const [
        SpyJamServerDto(id: 'a', name: 'Cộng đồng Spytify', iconText: 'CD'),
      ];
      final songs = [
        for (var i = 0; i < 12; i++)
          TrackItem(
            id: 'yt_$i',
            title: 'Bài $i',
            artist: 'Ca sĩ',
            album: '',
            durationSecs: BigInt.from(200),
            pathOrUrl: 'yt_$i',
            source: TrackSource.youTube,
          ),
      ];
      final all = <String, _Open>{
        ...dialogs,
        'queue': showQueueModal,
        'appearance': showAppearanceDialog,
        'download album': (x, c) => showAlbumDownloadOptionsModal(
          x,
          c,
          albumId: 'a',
          albumTitle: 'Đêm',
          tracks: songs,
        ),
      };
      for (final MapEntry(key: name, value: open) in all.entries) {
        final context = tester.element(find.byType(Scaffold).first);
        open(context, controller);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        final close = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byIcon(Icons.close_rounded),
            )
            .first;
        final button = find.ancestor(
          of: close,
          matching: find.byType(IconButton),
        );
        final box = tester.getRect(button.evaluate().isEmpty ? close : button);
        expect(box.top, greaterThanOrEqualTo(top), reason: name);
        expect(
          tester.getRect(find.byType(Dialog)).bottom,
          lessThanOrEqualTo(size.height),
          reason: name,
        );
        await tester.tapAt(box.center);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing, reason: name);
      }
    });
  }

  for (final size in const [Size(360, 740), Size(390, 844), Size(1040, 640)]) {
    testWidgets('dialogs fit a ${size.width.toInt()} wide window', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();
      controller.spyServers = const [
        SpyJamServerDto(id: 'a', name: 'Cộng đồng Spytify', iconText: 'CD'),
      ];

      for (final MapEntry(key: name, value: open) in dialogs.entries) {
        final context = tester.element(find.byType(Scaffold).first);
        open(context, controller);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget, reason: name);
        expect(tester.takeException(), isNull, reason: name);
        Navigator.of(context, rootNavigator: true).pop();
        await tester.pumpAndSettle();
      }
    });
  }
}
