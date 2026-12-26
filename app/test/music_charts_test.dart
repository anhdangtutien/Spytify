import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/music_charts_service.dart';

void main() {
  test('V-Pop keeps only Vietnamese songs from the Vietnam chart', () {
    Map<String, Object?> song(String title, String artist) => {
      'id': title,
      'name': title,
      'artistName': artist,
    };
    final chart = MusicChartsService.parseAppleMusic({
      'feed': {
        'results': [
          song('Nơi Này Có Anh', 'Sơn Tùng M-TP'),
          song('Christmas Love', 'Jimin'),
          song('Chăm Hoa', 'MONO'),
          song('Waiting For You', 'MONO'),
          song('Pelo Suelto É Você', 'João'),
          song('Người Im Lặng Gặp Người Hay Nói', 'HIEUTHUHAI'),
        ],
      },
    }, 'V-Pop');
    expect(MusicChartsService.keepVietnamese(chart).map((t) => t.title), [
      'Nơi Này Có Anh',
      'Chăm Hoa',
      'Waiting For You',
      'Người Im Lặng Gặp Người Hay Nói',
    ]);
  });

  test('Reads the iTunes chart', () {
    final chart = MusicChartsService.parseItunes({
      'feed': {
        'entry': [
          {
            'im:name': {'label': 'Golden'},
            'im:artist': {'label': 'HUNTR/X'},
            'im:image': [
              {'label': 'https://a/55x55bb.png'},
              {'label': 'https://a/170x170bb.png'},
            ],
            'id': {
              'attributes': {'im:id': '7'},
            },
          },
          {'im:name': 'hỏng'},
        ],
      },
    }, 'US-UK');
    expect(chart.single.id, 'am_7');
    expect(chart.single.title, 'Golden');
    expect(chart.single.coverArt, 'https://a/600x600bb.jpg');
    expect(MusicChartsService.parseItunes(null, 'US-UK'), isEmpty);
  });
}
