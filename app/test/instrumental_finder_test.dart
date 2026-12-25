import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/instrumental_finder.dart';
import 'package:spytify_ferrum/services/music_charts_service.dart';
import 'package:spytify_ferrum/src/rust/models.dart';

SearchResultItem _result(int secs, String title, [String channel = 'Kênh']) =>
    SearchResultItem(
      title: title,
      artist: channel,
      album: '',
      durationSecs: BigInt.from(secs),
      source: TrackSource.youTube,
      urlOrId: title,
    );

void main() {
  test('Picks an instrumental with the same length and key', () {
    final found = findInstrumental(
      [
        _result(262, 'Addiction - LONOWN [Instrumental 0.8X Slowed]'),
        _result(210, 'Doja Cat - Addiction (Karaoke)'),
        _result(209, 'addiction', 'LONOWN & Asenssia'),
        _result(209, 'LONOWN - addiction ft. Asenssia [INSTRUMENTAL]'),
      ],
      title: 'addiction',
      artist: 'LONOWN',
      durationSecs: 209,
    );
    expect(found?.title, 'LONOWN - addiction ft. Asenssia [INSTRUMENTAL]');
  });

  test('Handles messy YouTube names and Vietnamese titles', () {
    final candidates = [
      _result(
        251,
        '[ Karaoke ] Chúng Ta Của Tương Lai Hạ 1 Tone - Sơn Tùng MTP',
      ),
      _result(251, '(Guitar  Karaoke) Chúng Ta Của Tương Lai - Sơn Tùng M-TP'),
      _result(
        251,
        'KARAOKE CHÚNG TA CỦA TƯƠNG LAI - SƠN TÙNG MTP (BEAT GỐC CÓ BÈ)',
      ),
      _result(313, 'SƠN TÙNG M-TP | CHÚNG TA CỦA HIỆN TẠI | KARAOKE VERSION'),
    ];
    final found = findInstrumental(
      candidates,
      title: 'SƠN TÙNG M-TP | CHÚNG TA CỦA TƯƠNG LAI | OFFICIAL MUSIC VIDEO',
      artist: 'Sơn Tùng M-TP Official',
      durationSecs: 250,
    );
    expect(found, candidates[2]);
  });

  test('Returns nothing when only other lengths or songs exist', () {
    expect(
      findInstrumental(
        [
          _result(283, "Arctic Monkeys - Do I Wanna Know? (Karaoke Version)"),
          _result(264, 'Arctic Monkeys - Do I Wanna Know? (Piano Karaoke)'),
          _result(264, 'Arctic Monkeys - I Wanna Be Yours [Karaoke]'),
        ],
        title: 'Arctic Monkeys - Do I Wanna Know? (Live)',
        artist: 'Official Arctic Monkeys',
        durationSecs: 263,
      ),
      isNull,
    );
  });

  test('Reads Deezer charts and drops repeated songs', () {
    Map<String, Object?> song(int id, int rank) => {
      'id': id,
      'title': 'Bài ${id % 2}',
      'rank': rank,
      'duration': 200,
      'artist': {'name': 'Ca sĩ'},
      'album': {'cover_big': 'https://img'},
    };
    final body = {
      'data': [song(1, 5), song(2, 9), song(3, 7)],
    };
    final chart = MusicChartsService.parseDeezer(body, 'EDM');
    expect(chart.map((t) => t.id), ['dz_1', 'dz_2']);
    final ballads = MusicChartsService.parseDeezer(body, 'Ballad');
    expect(ballads.map((t) => t.id), ['dz_2', 'dz_3']);
    expect(MusicChartsService.parseDeezer({'error': 1}, 'EDM'), isEmpty);
  });
}
