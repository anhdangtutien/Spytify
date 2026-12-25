class AppStrings {
  const AppStrings._({
    required this.home,
    required this.catalog,
    required this.search,
    required this.library,
    required this.spyjam,
    required this.settings,
    required this.searchHint,
    required this.smartDjHeading,
    required this.settingsTitle,
    required this.playAlbumMix,
    required this.openLocalFile,
    required this.remoteTitle,
    required this.homeShort,
    required this.libraryShort,
    required this.appearance,
    required this.myAlbums,
    required this.favorites,
    required this.homeNav,
    required this.localMusic,
    required this.youTube,
    required this.soundCloud,
    required this.audius,
  });

  final String home;
  final String catalog;
  final String search;
  final String library;
  final String spyjam;
  final String settings;
  final String searchHint;
  final String smartDjHeading;
  final String settingsTitle;
  final String playAlbumMix;
  final String openLocalFile;
  final String remoteTitle;
  final String homeShort;
  final String libraryShort;
  final String appearance;
  final String myAlbums;
  final String favorites;
  final String homeNav;
  final String localMusic;
  final String youTube;
  final String soundCloud;
  final String audius;

  static AppStrings of(String locale) {
    if (locale == 'en') {
      return const AppStrings._(
        home: 'Home',
        catalog: 'Spytify Artist',
        search: 'Search',
        library: 'Library',
        spyjam: 'Spy Jam',
        settings: 'Settings',
        searchHint: 'Search or paste a link',
        smartDjHeading: 'Discover music with Smart DJ',
        settingsTitle: 'Ferrum Desktop Settings',
        playAlbumMix: 'Play Album Mix',
        openLocalFile: 'Open local file',
        remoteTitle: 'Spytify Remote Control',
        homeShort: 'Home',
        libraryShort: 'Library',
        appearance: 'Theme',
        myAlbums: 'My Albums',
        favorites: 'Favorites',
        homeNav: 'Home & Smart DJ',
        localMusic: 'On this device',
        youTube: 'YouTube',
        soundCloud: 'SoundCloud',
        audius: 'Audius',
      );
    }
    return const AppStrings._(
      home: 'Trang chủ',
      catalog: 'Spytify Artist',
      search: 'Tìm kiếm',
      library: 'Thư viện',
      spyjam: 'Spy Jam',
      settings: 'Cài đặt',
      searchHint: 'Tìm bài, dán link',
      smartDjHeading: 'Khám phá âm nhạc cùng Smart DJ',
      settingsTitle: 'Cài đặt Ferrum Desktop',
      playAlbumMix: 'Phát Album Mix',
      openLocalFile: 'Mở file local',
      remoteTitle: 'Điều khiển từ xa (Spytify Remote)',
      homeShort: 'Trang chủ',
      libraryShort: 'Kho nhạc',
      appearance: 'Giao diện',
      myAlbums: 'Album của bạn',
      favorites: 'Yêu thích',
      homeNav: 'Trang chủ & Smart DJ',
      localMusic: 'Nhạc trên máy',
      youTube: 'YouTube',
      soundCloud: 'SoundCloud',
      audius: 'Audius',
    );
  }
}
