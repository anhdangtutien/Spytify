import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

TrackItem _t(String id, String title, String artist) => TrackItem(
  id: id,
  title: title,
  artist: artist,
  album: '',
  durationSecs: BigInt.from(200),
  pathOrUrl: id,
  source: TrackSource.youTube,
);

void main() {
  test('matchesSmartDjLanguage filters Vietnamese, English, Japanese, Korean, Chinese', () {
    final viSong = _t('1', 'Chúng Ta Của Hiện Tại', 'Sơn Tùng M-TP');
    final enSong = _t('2', 'Blinding Lights', 'The Weeknd');
    final jaSong = _t('3', '夜に駆ける', 'YOASOBI');
    final koSong = _t('4', '사랑을 했다', 'iKON');
    final zhSong = _t('5', '告白氣球', '周杰倫');

    for (final song in [viSong, enSong, jaSong, koSong, zhSong]) {
      expect(matchesSmartDjLanguage(song, 'auto'), isTrue);
    }

    expect(matchesSmartDjLanguage(viSong, 'vi'), isTrue);
    expect(matchesSmartDjLanguage(enSong, 'vi'), isFalse);
    expect(matchesSmartDjLanguage(jaSong, 'vi'), isFalse);

    expect(matchesSmartDjLanguage(enSong, 'en'), isTrue);
    expect(matchesSmartDjLanguage(viSong, 'en'), isFalse);
    expect(matchesSmartDjLanguage(jaSong, 'en'), isFalse);
    expect(matchesSmartDjLanguage(koSong, 'en'), isFalse);

    expect(matchesSmartDjLanguage(jaSong, 'ja'), isTrue);
    expect(matchesSmartDjLanguage(enSong, 'ja'), isFalse);

    expect(matchesSmartDjLanguage(koSong, 'ko'), isTrue);
    expect(matchesSmartDjLanguage(viSong, 'ko'), isFalse);

    expect(matchesSmartDjLanguage(zhSong, 'zh'), isTrue);
    expect(matchesSmartDjLanguage(jaSong, 'zh'), isFalse);
  });

  test('setSmartDjLanguage updates state and filters similarTracks', () async {
    final c = FerrumController();
    c.similarTracks = [
      _t('1', 'Nơi Này Có Anh', 'Sơn Tùng M-TP'),
      _t('2', 'Shape of You', 'Ed Sheeran'),
      _t('3', 'Lemon', '米津玄師'),
    ];

    await c.setSmartDjLanguage('vi');
    expect(c.smartDjLanguage, 'vi');
    expect(c.similarTracks.map((t) => t.id), ['1']);

    await c.setSmartDjLanguage('auto');
    expect(c.smartDjLanguage, 'auto');
    c.dispose();
  });
}
