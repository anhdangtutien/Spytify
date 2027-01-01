import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/artist_albums.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/playlist_import.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart' show kSpyTextFont;
import 'package:spytify_ferrum/widgets/artist_albums_modal.dart';

TrackItem _song(int i, {String artist = 'HIEUTHUHAI'}) => TrackItem(
  id: 'yt_$i',
  title: 'Bài hát $i',
  artist: artist,
  album: 'Ai Cũng Phải Bắt Đầu Từ Đâu Đó',
  durationSecs: BigInt.from(210),
  pathOrUrl: 'vid_$i',
  source: TrackSource.youTube,
);

const _kArtist = AlbumArtistDto(
  id: 'UC1234567890',
  name: 'HIEUTHUHAI',
  picture: null,
);

const _kAlbum1 = AlbumHitDto(
  id: 'MPREb_album1',
  title: 'Ai Cũng Phải Bắt Đầu Từ Đâu Đó',
  artist: 'HIEUTHUHAI',
  year: 2023,
  coverArt: null,
  kind: AlbumKind.album,
);

const _kAlbum2 = AlbumHitDto(
  id: 'MPREb_album2',
  title: 'Không Thể Say',
  artist: 'HIEUTHUHAI',
  year: 2024,
  coverArt: null,
  kind: AlbumKind.album,
);

const _kSingle1 = AlbumHitDto(
  id: 'MPREb_single1',
  title: 'Ngủ Một Mình',
  artist: 'HIEUTHUHAI',
  year: 2022,
  coverArt: null,
  kind: AlbumKind.single,
);

class _TestAlbumController extends FerrumController {
  _TestAlbumController() : super(rustReady: false) {
    locale = 'vi';
  }

  Future<List<TrackItem>> Function(String query, String filter)? onReadTracks;
  Future<AlbumSearchDto> Function(String query)? onReadAlbums;
  Future<ArtistAlbumsDto> Function(String artistId)? onReadArtistAlbums;
  Future<ExternalPlaylistResult> Function(String url)? onReadExternal;

  int trackCalls = 0;
  int albumCalls = 0;
  Map<String, int> artistListenerMap = const {};

  @override
  List<int> readArtistListeners(List<String> names) => [
    for (final name in names) artistListenerMap[name.toLowerCase()] ?? 0,
  ];

  @override
  Future<List<TrackItem>> readSearchTracks(
    String query,
    String sourceFilter,
  ) async {
    trackCalls++;
    if (onReadTracks != null) return onReadTracks!(query, sourceFilter);
    return [_song(1), _song(2), _song(3)];
  }

  @override
  Future<AlbumSearchDto> readAlbums(String query) async {
    albumCalls++;
    if (onReadAlbums != null) return onReadAlbums!(query);
    return const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1, _kAlbum2]);
  }

  @override
  Future<ArtistAlbumsDto> readArtistAlbums(String artistId) async {
    if (onReadArtistAlbums != null) return onReadArtistAlbums!(artistId);
    return const ArtistAlbumsDto(
      artist: _kArtist,
      albums: [_kAlbum1, _kAlbum2],
      singles: [_kSingle1],
    );
  }

  @override
  Future<ExternalPlaylistResult> readExternalPlaylist(String url) async {
    if (onReadExternal != null) return onReadExternal!(url);
    return ExternalPlaylistResult(
      provider: 'youtube_music',
      title: _kAlbum1.title,
      coverArt: null,
      tracks: [_song(10), _song(11), _song(12)],
      total: 3,
      needsMatch: false,
    );
  }
}

void main() {
  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    final tag = '${size.width.toInt()}x${size.height.toInt()}';

    Future<_TestAlbumController> pumpSearch(
      WidgetTester tester, {
      _TestAlbumController? controller,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = controller ?? _TestAlbumController();
      c.setSection(NavSection.search);
      await tester.pumpWidget(SpytifyFerrumApp(controller: c));
      await tester.pumpAndSettle();
      return c;
    }

    group('Album search ($tag)', () {
      testWidgets(
        '1. Shows album shelf and opens album modal with tracks in order',
        (tester) async {
          final c = await pumpSearch(tester);
          await c.search('hieuthuhai');
          await tester.pumpAndSettle();

          expect(find.text('Album'), findsOneWidget);
          expect(find.text('Xem tất cả'), findsOneWidget);
          expect(find.text(_kAlbum1.title), findsOneWidget);

          // Dãy Album nằm sau Nghệ sĩ và trước Các bài khác.
          final artistY = tester.getTopLeft(find.text('Nghệ sĩ')).dy;
          final albumY = tester.getTopLeft(find.text('Album')).dy;
          expect(albumY, greaterThan(artistY));

          // Bấm vào album mở khung với đủ bài đúng thứ tự.
          await tester.ensureVisible(find.text(_kAlbum1.title));
          await tester.tap(find.text(_kAlbum1.title));
          await tester.pumpAndSettle();

          expect(find.byType(Dialog), findsOneWidget);
          expect(find.text('Lưu vào thư viện'), findsOneWidget);
          final y10 = tester.getTopLeft(find.text('Bài hát 10')).dy;
          final y11 = tester.getTopLeft(find.text('Bài hát 11')).dy;
          final y12 = tester.getTopLeft(find.text('Bài hát 12')).dy;
          expect(y10, lessThan(y11));
          expect(y11, lessThan(y12));

          // Đóng khung album rồi mở Xem tất cả.
          await tester.tap(find.byTooltip('Đóng'));
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsNothing);
          await Scrollable.ensureVisible(
            tester.element(find.text('Xem tất cả')),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Xem tất cả'));
          await tester.pumpAndSettle();

          expect(find.text('Album (2)'), findsOneWidget);
          expect(find.text('Đĩa đơn, EP (1)'), findsOneWidget);
          await tester.tap(find.text('Đĩa đơn, EP (1)'));
          await tester.pumpAndSettle();
          expect(find.text(_kSingle1.title), findsOneWidget);
          expect(find.text('Đĩa đơn, 2022'), findsOneWidget);
        },
      );

      testWidgets(
        '2. Tracks before albums shows skeleton; albums before tracks has no error',
        (tester) async {
          final albumsWait = Completer<AlbumSearchDto>();
          final c = _TestAlbumController()
            ..onReadAlbums = (_) => albumsWait.future;
          await pumpSearch(tester, controller: c);

          unawaited(c.search('hieuthuhai'));
          await tester.pump();
          await tester.pump();

          expect(
            find.byKey(const Key('search_albums_skeleton')),
            findsOneWidget,
          );
          expect(find.text('Bài hát 1'), findsOneWidget);

          albumsWait.complete(
            const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1]),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('search_albums_skeleton')), findsNothing);
          expect(find.text(_kAlbum1.title), findsOneWidget);

          // Album về trước bài: không lỗi.
          final tracksWait = Completer<List<TrackItem>>();
          c.onReadTracks = (_, _) => tracksWait.future;
          c.onReadAlbums = (_) async =>
              const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum2]);
          unawaited(c.search('hieuthuhai 2'));
          await tester.pump();
          await tester.pump();
          expect(tester.takeException(), isNull);

          tracksWait.complete([_song(1), _song(2)]);
          await tester.pumpAndSettle();
          expect(find.text(_kAlbum2.title), findsOneWidget);
          expect(find.text('Bài hát 1'), findsOneWidget);
        },
      );

      testWidgets(
        '3. Searching A then B immediately ignores late albums from A',
        (tester) async {
          final albumsA = Completer<AlbumSearchDto>();
          final c = _TestAlbumController()
            ..onReadAlbums = (q) async {
              if (q == 'artist A') return albumsA.future;
              return const AlbumSearchDto(artist: null, albums: [_kAlbum2]);
            };
          await pumpSearch(tester, controller: c);

          unawaited(c.search('artist A'));
          await tester.pump();
          await c.search('artist B');
          await tester.pumpAndSettle();

          albumsA.complete(
            const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1]),
          );
          await tester.pumpAndSettle();

          expect(find.text(_kAlbum2.title), findsOneWidget);
          expect(find.text(_kAlbum1.title), findsNothing);
        },
      );

      testWidgets(
        '4. Album error keeps tracks visible and retry only reloads albums',
        (tester) async {
          var fail = true;
          final c = _TestAlbumController()
            ..onReadAlbums = (_) async {
              if (fail) throw 'Không tải được album.';
              return const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1]);
            };
          await pumpSearch(tester, controller: c);

          await c.search('hieuthuhai');
          await tester.pumpAndSettle();

          expect(find.text('Bài hát 1'), findsOneWidget);
          expect(find.text('Không tải được album.'), findsOneWidget);
          expect(find.text('Thử lại'), findsOneWidget);
          expect(c.statusNotice, isNull);
          final tracksBefore = c.trackCalls;
          final albumsBefore = c.albumCalls;

          fail = false;
          await tester.ensureVisible(find.text('Thử lại'));
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();

          expect(c.trackCalls, tracksBefore);
          expect(c.albumCalls, albumsBefore + 1);
          expect(find.text(_kAlbum1.title), findsOneWidget);
        },
      );

      testWidgets('a famous album takes the top spot and opens', (tester) async {
        const am = AlbumHitDto(
          id: 'MPREb_am',
          title: 'AM',
          artist: 'Arctic Monkeys',
          year: 2013,
          coverArt: null,
          kind: AlbumKind.album,
        );
        final c = _TestAlbumController()
          ..onReadTracks = ((_, _) async => [
            _song(1, artist: 'T-Chenxi'),
            _song(2, artist: 'T-Chenxi'),
            _song(3, artist: 'Arctic Monkeys'),
          ])
          ..onReadAlbums = (_) async =>
              const AlbumSearchDto(artist: null, albums: [am], top: am);
        await pumpSearch(tester, controller: c);
        await c.search('am');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Album, Arctic Monkeys, 2013'), findsOneWidget);
        final artists = find.text('Arctic Monkeys').evaluate();
        expect(artists, isNotEmpty);
        await Scrollable.ensureVisible(
          tester.element(find.text('Mở album')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mở album'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        await tester.tap(find.byTooltip('Đóng'));
        await tester.pumpAndSettle();

        c.onReadAlbums = (_) async =>
            const AlbumSearchDto(artist: null, albums: []);
        await c.search('khác');
        await tester.pumpAndSettle();
        expect(find.text('Mở album'), findsNothing);
      });

      testWidgets('5. No albums hides the Album section completely', (
        tester,
      ) async {
        final c = _TestAlbumController()
          ..onReadAlbums = (_) async =>
              const AlbumSearchDto(artist: null, albums: []);
        await pumpSearch(tester, controller: c);

        await c.search('chay ngay di');
        await tester.pumpAndSettle();

        expect(find.text('Bài hát 1'), findsOneWidget);
        expect(find.text('Album'), findsNothing);
      });

      testWidgets('6. Albums without tracks still show the album shelf', (
        tester,
      ) async {
        final c = _TestAlbumController();
        c.onReadTracks = (_, _) async => const [];
        c.onReadAlbums = (_) async =>
            const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1]);
        await pumpSearch(tester, controller: c);

        await c.search('chi co album');
        await tester.pumpAndSettle();

        expect(find.text('Chưa bắt được sóng'), findsNothing);
        expect(find.text('Album'), findsOneWidget);
        expect(find.text(_kAlbum1.title), findsOneWidget);
        expect(
          find.text('Không có bài nào khớp với “chi co album”.'),
          findsOneWidget,
        );
      });

      testWidgets(
        '7. Both tracks and albums fail: full error screen and retry reloads both',
        (tester) async {
          var offline = true;
          final c = _TestAlbumController();
          c.onReadTracks = (_, _) async {
            if (offline) throw 'Mất kết nối mạng';
            return [_song(1), _song(2)];
          };
          c.onReadAlbums = (_) async {
            if (offline) throw 'Không tải được album.';
            return const AlbumSearchDto(artist: _kArtist, albums: [_kAlbum1]);
          };
          await pumpSearch(tester, controller: c);

          await c.search('hieuthuhai');
          await tester.pumpAndSettle();

          expect(find.text('Chưa bắt được sóng'), findsOneWidget);
          expect(find.textContaining('Mất kết nối mạng'), findsOneWidget);
          expect(find.text('Không tải được album.'), findsNothing);
          expect(find.text('Thử lại'), findsOneWidget);
          final tracksBefore = c.trackCalls;
          final albumsBefore = c.albumCalls;

          offline = false;
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();

          expect(c.trackCalls, tracksBefore + 1);
          expect(c.albumCalls, albumsBefore + 1);
          expect(find.text('Bài hát 1'), findsOneWidget);
          expect(find.text(_kAlbum1.title), findsOneWidget);
        },
      );

      testWidgets(
        '9. Famous artist ranks above obscure channel; Vietnamese artist with 0 listeners stays visible',
        (tester) async {
          final c = _TestAlbumController();
          c.artistListenerMap = {'arctic monkeys': 846};
          c.onReadAlbums = (_) async =>
              const AlbumSearchDto(artist: null, albums: []);
          c.onReadTracks = (_, _) async => [
            _song(1, artist: 'Random Cover Guy'),
            _song(2, artist: 'Random Cover Guy'),
            _song(3, artist: 'Arctic Monkeys'),
            _song(4, artist: 'Arctic Monkeys'),
            _song(5, artist: 'Đen Vâu'),
            _song(6, artist: 'Đen Vâu'),
          ];
          await pumpSearch(tester, controller: c);

          await c.search('rock');
          await tester.pumpAndSettle();

          // Dãy Nghệ sĩ chỉ giữ Arctic Monkeys (846) đứng trước Đen Vâu (VN, 0),
          // ẩn Random Cover Guy (0 người nghe, không khớp, không dấu VN, < 3 bài).
          expect(find.text('Nghệ sĩ · 2 bài'), findsNWidgets(2));
          final arcticX = tester.getTopLeft(find.text('Arctic Monkeys').first).dx;
          final denX = tester.getTopLeft(find.text('Đen Vâu').first).dx;
          expect(arcticX, lessThan(denX));
        },
      );

      testWidgets(
        '8. Tapping a genre tile then switching filter never calls album search',
        (tester) async {
          final c = await pumpSearch(tester);
          expect(c.albumCalls, 0);

          await tester.tap(find.text('K-Pop'));
          await tester.pumpAndSettle();
          expect(c.albumCalls, 0);

          // Bài tìm được cũng ghi nguồn YouTube; nút lọc nằm trên cùng.
          await tester.tap(find.text('YouTube').first);
          await tester.pumpAndSettle();
          expect(c.searchFilter, 'youtube');
          expect(c.albumCalls, 0);
        },
      );
    });
  }

  group('Album card layout with real font', () {
    setUpAll(() async {
      final font = File('assets/fonts/BeVietnamPro-Bold.ttf');
      await (FontLoader(kSpyTextFont)..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    });

    const longAlbum = AlbumHitDto(
      id: 'MPREb_long1',
      title: 'Ai Cũng Phải Bắt Đầu Từ Đâu Đó (Deluxe Edition 2026)',
      artist: 'HIEUTHUHAI',
      year: 2023,
      coverArt: null,
      kind: AlbumKind.album,
    );

    for (final width in const [360.0, 700.0, 1440.0]) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets(
          'no overflow at width ${width.toInt()} and textScale $scale',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 900);
            addTearDown(tester.view.reset);

            final c = _TestAlbumController();
            c.onReadAlbums = (_) async => const AlbumSearchDto(
              artist: _kArtist,
              albums: [longAlbum, _kAlbum2],
            );
            c.onReadArtistAlbums = (_) async => const ArtistAlbumsDto(
              artist: _kArtist,
              albums: [longAlbum, _kAlbum2],
              singles: [_kSingle1],
            );
            c.setSection(NavSection.search);

            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 900),
                  textScaler: TextScaler.linear(scale),
                ),
                child: SpytifyFerrumApp(controller: c),
              ),
            );
            await tester.pumpAndSettle();

            await c.search('hieuthuhai');
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // Mở lưới "Xem tất cả" và kiểm tra không tràn chữ.
            // Hàm này chỉ xong khi đóng cửa sổ, nên không chờ nó ở đây.
            unawaited(
              showArtistAlbumsModal(
                tester.element(find.byType(Scaffold).first),
                c,
                artist: _kArtist,
                onOpenAlbum: (_) {},
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text(longAlbum.title), findsWidgets);
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(const SizedBox());
          },
        );
      }
    }
  });
}
