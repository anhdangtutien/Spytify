import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/audio_engine.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/playback_extras.dart';
import 'package:spytify_ferrum/src/rust/settings_store.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/src/rust/updater.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

enum NavSection { home, catalog, search, library, spyjam, settings }

enum SleepTimerMode { off, duration, endOfTrack, endOfAlbum }

class FerrumController extends ChangeNotifier {
  FerrumController({this.rustReady = false, String? initError}) {
    if (!rustReady && initError != null && initError.isNotEmpty) {
      statusNotice = 'Chế độ xem trước (chưa nạp được lõi Rust): $initError';
    }
  }

  bool rustReady;
  NavSection section = NavSection.home;
  bool sidebarExpanded = true;
  final List<NavSection> _navBackStack = [];
  final List<NavSection> _navForwardStack = [];
  bool get canGoBack => _navBackStack.isNotEmpty;
  bool get canGoForward => _navForwardStack.isNotEmpty;
  SpyThemeMode themeMode = SpyThemeMode.liquidGlassDark;
  SpyAccentPreset accentPreset = kSpyAccentPresets[0];

  rust.CoreInfo? coreInfo;
  rust.PerformanceProfileDto profile = const rust.PerformanceProfileDto(
    mode: 'medium',
    visualizerFps: 90,
    timelineFps: 60,
    christmasFps: 60,
    lowPowerEffects: false,
  );

  PlaybackSnapshot snapshot = PlaybackSnapshot(
    isPlaying: false,
    isLoading: false,
    hasTrack: false,
    trackId: '',
    title: '',
    artist: '',
    source: '',
    path: '',
    positionSec: 0,
    durationSec: BigInt.zero,
    volume: 0.8,
    eqEnabled: true,
    vocalCut: false,
    eqBands: Float32List(10),
    bassDb: 0,
    midDb: 0,
    trebleDb: 0,
    repeatMode: 'all',
    shuffle: false,
    queueLen: 0,
    queueIndex: 0,
    spectrumLevels: Float32List(24),
  );

  List<EqPresetDto> eqPresets = [];
  List<TrackItem> queue = [];
  RecapSummaryDto? recap;
  SleepTimerMode sleepMode = SleepTimerMode.off;
  DateTime? sleepEndsAt;
  Timer? _sleepTimer;
  String _lastPolledTrackId = '';
  int _lastPolledQueueIndex = 0;

  String searchQuery = '';
  String searchFilter = 'all';
  bool searchLoading = false;
  List<TrackItem> searchResults = [];

  List<TrackItem> favorites = [];
  List<TrackItem> history = [];
  List<TrackItem> localTracks = [];
  Set<String> favoriteIds = {};
  String localFolderPath = '';
  int libraryTab = 0;
  int profileAvatarPreset = 0;
  String? profileAvatarPath;
  String? profileBannerPath;

  // Chặng 4: Albums & Updater
  List<AlbumSummary> albums = [];
  String? selectedAlbumId;
  List<TrackItem> selectedAlbumTracks = [];
  final Map<String, List<TrackItem>> _mockAlbumTracks = {};
  ReleaseInfoDto? updateInfo;
  bool updateChecking = false;

  // Chặng 5: Cloud Auth (DPAPI), SpyJam & Christmas snow
  AuthSessionDto authSession = const AuthSessionDto(
    userId: '',
    email: '',
    displayName: '',
    authenticated: false,
  );
  bool authLoading = false;
  bool accountPaused = false;
  List<SpyJamServerDto> spyServers = [];
  List<SpyJamChannelDto> spyChannels = [];
  List<SpyJamMessageDto> spyMessages = [];
  String? activeServerId;
  String? activeChannelId;
  final Map<String, String> spyServerDescriptions = {};
  final Map<String, String> spyServerAccents = {};
  final Map<String, int> spyServerMemberLimits = {};
  final Map<String, bool> spyServerAllowInvites = {};
  final Map<String, String> spyServerNicknames = {};
  bool inVoiceCall = false;
  bool micMuted = false;
  String voiceRoomName = '';
  bool snowEnabled = true;
  bool snowMeltEnabled = true;

  // Chặng 7-9: Splash, Language, Smart DJ, Lyrics & 2FA TOTP
  bool isBootstrapping = false;
  String locale = 'vi';
  double _preMuteVolume = 0.8;
  String selectedMood = 'US-UK';
  List<TrackItem> smartDjTracks = [];
  bool smartDjLoading = false;
  LyricsDataDto? currentLyrics;
  bool lyricsLoading = false;
  String? totpSecret;
  String? totpUri;
  bool? totpVerified;

  // Chặng 10-12: Settings Persistence, Catalog, Remote, Crossfade & MiniPlayer
  int crossfadeSecs = 12;
  String visualizerStyle = 'bars';
  bool miniPlayerMode = false;
  bool floatingMiniPlayer = false;
  bool playerBarOpen = false;
  String remotePairingCode = 'SPY-7492';
  bool remoteRunning = false;
  String remoteUrl = 'https://www.spytify.stream/remote';
  CatalogOverviewDto? catalogOverview;
  bool catalogLoading = false;
  String? selectedCatalogAlbumId;

  bool discordRpcEnabled = false;
  String discordClientId = '1324567890123456789';
  bool isAppVisible = true;
  String? statusNotice;
  String? dpapiStatus;
  Timer? _pollTimer;

  SpyPalette get palette => SpyPalette.of(themeMode, accentPreset.color);

  Future<void> bootstrap() async {
    if (!rustReady) {
      await loadSmartDj(selectedMood);
      return;
    }
    isBootstrapping = true;
    notifyListeners();
    try {
      coreInfo = await rust.coreInfo();
      final saved = await rust.loadAppSettings();
      themeMode = SpyThemeMode.values.firstWhere(
        (m) => m.name == saved.themeMode,
        orElse: () => SpyThemeMode.liquidGlassDark,
      );
      accentPreset = kSpyAccentPresets.firstWhere(
        (a) => a.id == saved.accentId,
        orElse: () => kSpyAccentPresets[0],
      );
      locale = saved.locale == 'en' ? 'en' : 'vi';
      crossfadeSecs = saved.crossfadeSecs.clamp(0, 12);
      visualizerStyle = switch (saved.visualizerStyle) {
        'dots' => 'dots',
        'ribbon' => 'ribbon',
        _ => 'bars',
      };
      snowEnabled = saved.snowEnabled;
      snowMeltEnabled = saved.snowMeltEnabled;
      discordRpcEnabled = saved.discordRpcEnabled;
      if (saved.discordClientId.trim().isNotEmpty) {
        discordClientId = saved.discordClientId.trim();
      }
      profile = await rust.getPerformanceProfile(mode: saved.performanceMode);
      snapshot = await rust.audioSnapshot();
      await rust.audioSetCrossfade(secs: crossfadeSecs);
      await setVolume(saved.volume);
      authSession = await rust.authRestoreSession();
      await loadEqPresets();
      await loadLibrary();
      await loadAlbums();
      await loadSmartDj(selectedMood);
    } catch (e) {
      statusNotice = 'Lỗi khởi tạo lõi Rust: $e';
    } finally {
      isBootstrapping = false;
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> loadLibrary() async {
    if (!rustReady) return;
    try {
      favorites = await rust.libraryGetFavorites();
      history = await rust.libraryGetHistory(limit: 80);
      favoriteIds = favorites.map((t) => t.id).toSet();
      notifyListeners();
    } catch (_) {}
  }

  void setSection(NavSection next) {
    if (section == next) return;
    _navBackStack.add(section);
    if (_navBackStack.length > 30) {
      _navBackStack.removeAt(0);
    }
    _navForwardStack.clear();
    _openSection(next);
  }

  void _openSection(NavSection next) {
    section = next;
    if (next == NavSection.spyjam) {
      sidebarExpanded = false;
    }
    if (next == NavSection.library) {
      loadLibrary();
      loadAlbums();
    } else if (next == NavSection.catalog && catalogOverview == null) {
      loadCatalog();
    } else if (next == NavSection.spyjam && spyServers.isEmpty) {
      loadSpyJam();
    }
    notifyListeners();
  }

  void goBack() {
    if (_navBackStack.isEmpty) return;
    _navForwardStack.add(section);
    _openSection(_navBackStack.removeLast());
  }

  void goForward() {
    if (_navForwardStack.isEmpty) return;
    _navBackStack.add(section);
    _openSection(_navForwardStack.removeLast());
  }

  void setLibraryTab(int index) {
    final next = index.clamp(0, 6);
    libraryTab = next;
    if (section != NavSection.library) {
      setSection(NavSection.library);
      return;
    }
    notifyListeners();
  }

  void setProfileAvatarPreset(int index) {
    final next = index.clamp(0, 5);
    if (profileAvatarPreset == next) return;
    profileAvatarPreset = next;
    notifyListeners();
  }

  void setProfileAvatarPath(String? path) {
    final next = (path == null || path.trim().isEmpty) ? null : path.trim();
    if (profileAvatarPath == next) return;
    profileAvatarPath = next;
    notifyListeners();
  }

  void setProfileBannerPath(String? path) {
    final next = (path == null || path.trim().isEmpty) ? null : path.trim();
    if (profileBannerPath == next) return;
    profileBannerPath = next;
    notifyListeners();
  }

  void updateDisplayName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (authSession.displayName == clean) return;
    authSession = AuthSessionDto(
      userId: authSession.userId,
      email: authSession.email,
      displayName: clean,
      authenticated: authSession.authenticated,
    );
    notifyListeners();
  }

  void setPlayerBarOpen(bool open) {
    if (playerBarOpen == open) return;
    playerBarOpen = open;
    notifyListeners();
  }

  void toggleLocale() {
    setLocale(locale == 'vi' ? 'en' : 'vi');
  }

  void toggleSidebar() {
    sidebarExpanded = !sidebarExpanded;
    notifyListeners();
  }

  void setThemeMode(SpyThemeMode next) {
    if (themeMode == next) return;
    themeMode = next;
    _persistSettings();
    notifyListeners();
  }

  void cycleThemeMode() {
    const order = SpyThemeMode.values;
    final nextIdx = (order.indexOf(themeMode) + 1) % order.length;
    setThemeMode(order[nextIdx]);
  }

  void setAccentPreset(SpyAccentPreset preset) {
    if (accentPreset.id == preset.id) return;
    accentPreset = preset;
    _persistSettings();
    notifyListeners();
  }

  void setAppVisible(bool visible) {
    if (isAppVisible == visible) return;
    isAppVisible = visible;
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> setPerformanceMode(String mode) async {
    if (rustReady) {
      try {
        profile = await rust.getPerformanceProfile(mode: mode);
      } catch (_) {}
    } else {
      profile = switch (mode) {
        'high' => const rust.PerformanceProfileDto(
          mode: 'high',
          visualizerFps: 120,
          timelineFps: 60,
          christmasFps: 60,
          lowPowerEffects: false,
        ),
        'low' => const rust.PerformanceProfileDto(
          mode: 'low',
          visualizerFps: 60,
          timelineFps: 45,
          christmasFps: 45,
          lowPowerEffects: true,
        ),
        _ => const rust.PerformanceProfileDto(
          mode: 'medium',
          visualizerFps: 90,
          timelineFps: 60,
          christmasFps: 60,
          lowPowerEffects: false,
        ),
      };
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  void setSearchFilter(String nextFilter) {
    if (searchFilter == nextFilter) return;
    searchFilter = nextFilter;
    notifyListeners();
    if (searchQuery.trim().isNotEmpty) {
      search(searchQuery, filter: nextFilter);
    }
  }

  Future<void> search(String query, {String? filter}) async {
    final clean = query.trim();
    searchQuery = clean;
    if (filter != null) searchFilter = filter;
    if (clean.isEmpty) {
      searchResults = [];
      notifyListeners();
      return;
    }

    searchLoading = true;
    statusNotice = null;
    notifyListeners();

    final lowered = clean.toLowerCase();
    bool matches(TrackItem t) {
      return t.title.toLowerCase().contains(lowered) ||
          t.artist.toLowerCase().contains(lowered) ||
          t.album.toLowerCase().contains(lowered);
    }

    if (searchFilter == 'local') {
      searchResults = localTracks.where(matches).toList();
      searchLoading = false;
      if (searchResults.isEmpty) {
        statusNotice = 'Không tìm thấy kết quả phù hợp trong nhạc trên máy.';
      }
      notifyListeners();
      return;
    }

    if (searchFilter == 'catalog') {
      if (rustReady && catalogOverview == null) {
        try {
          catalogOverview = await rust.fetchCatalogOverview();
        } catch (_) {}
      }
      searchResults = (catalogOverview?.tracks ?? const <TrackItem>[])
          .where(matches)
          .toList();
      searchLoading = false;
      if (searchResults.isEmpty) {
        statusNotice = 'Không tìm thấy kết quả phù hợp trong Spytify Artist.';
      }
      notifyListeners();
      return;
    }

    if (!rustReady) {
      final mock = [
        TrackItem(
          id: 'yt_mock1',
          title: '$clean (Official Audio)',
          artist: 'Spytify Artist',
          album: 'YouTube Music',
          durationSecs: BigInt.from(214),
          pathOrUrl: 'mock_vid_1',
          source: TrackSource.youTube,
        ),
        TrackItem(
          id: 'aud_mock2',
          title: '$clean (320K Lossless Mix)',
          artist: 'Audius Producer',
          album: 'Audius Open Music',
          durationSecs: BigInt.from(196),
          pathOrUrl: 'https://api.audius.co/v1/tracks/mock2/stream',
          source: TrackSource.audius,
        ),
      ];
      searchResults = switch (searchFilter) {
        'youtube' =>
          mock.where((t) => t.source == TrackSource.youTube).toList(),
        'audius' => mock.where((t) => t.source == TrackSource.audius).toList(),
        'soundcloud' => const [],
        _ => mock,
      };
      searchLoading = false;
      if (searchResults.isEmpty) {
        statusNotice = 'Không tìm thấy kết quả phù hợp.';
      }
      notifyListeners();
      return;
    }

    try {
      final raw = await rust.searchTracks(
        query: clean,
        sourceFilter: searchFilter,
      );
      searchResults = raw.map(searchResultToTrackItem).toList();
      if (searchResults.isEmpty) {
        statusNotice = 'Không tìm thấy kết quả phù hợp.';
      }
    } catch (e) {
      statusNotice = 'Lỗi tìm kiếm: $e';
    } finally {
      searchLoading = false;
      notifyListeners();
    }
  }

  static TrackItem searchResultToTrackItem(SearchResultItem item) {
    final prefix = switch (item.source) {
      TrackSource.youTube => 'yt',
      TrackSource.audius => 'aud',
      TrackSource.soundCloud => 'sc',
      TrackSource.local => 'loc',
      TrackSource.catalog => 'cat',
    };
    return TrackItem(
      id: '${prefix}_${item.urlOrId}',
      title: item.title,
      artist: item.artist,
      album: item.album,
      durationSecs: item.durationSecs,
      pathOrUrl: item.urlOrId,
      coverArt: item.thumbnail,
      source: item.source,
    );
  }

  Future<void> playTrack(TrackItem track, {List<TrackItem>? queue}) async {
    final playQueue = (queue != null && queue.isNotEmpty) ? queue : [track];
    final idx = playQueue.indexWhere((t) => t.id == track.id);
    final startIdx = idx < 0 ? 0 : idx;

    if (!rustReady) {
      queue = List<TrackItem>.from(playQueue);
      playerBarOpen = true;
      snapshot = _copySnapshot(
        isPlaying: true,
        hasTrack: true,
        trackId: track.id,
        title: track.title,
        artist: track.artist,
        source: track.source.name.toLowerCase(),
        path: track.pathOrUrl,
        coverArt: track.coverArt,
        durationSec: track.durationSecs,
        positionSec: 0,
        queueLen: playQueue.length,
        queueIndex: startIdx,
      );
      _lastPolledTrackId = track.id;
      _lastPolledQueueIndex = startIdx;
      history = [
        track,
        ...history.where((t) => t.id != track.id),
      ].take(80).toList();
      notifyListeners();
      return;
    }

    statusNotice = 'Đang tải luồng "${track.title}"...';
    playerBarOpen = true;
    notifyListeners();
    try {
      snapshot = await rust.audioSetQueueAndPlay(
        tracks: playQueue,
        startIndex: startIdx,
      );
      queue = await rust.audioGetQueue();
      _lastPolledTrackId = snapshot.trackId;
      _lastPolledQueueIndex = snapshot.queueIndex;
      final snapErr = snapshot.lastError?.trim() ?? '';
      statusNotice = snapErr.isNotEmpty ? snapErr : null;
      await loadLibrary();
      await _syncDiscordRpc();
    } catch (e) {
      statusNotice = 'Không thể phát "${track.title}": $e';
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> playLocal({
    required String path,
    String? title,
    String? artist,
  }) async {
    final cleanPath = path.trim().replaceAll('"', '');
    if (cleanPath.isEmpty) {
      statusNotice = 'Nhập đường dẫn file nhạc (.mp3, .flac, .wav, .ogg)';
      notifyListeners();
      return;
    }
    final fallbackTitle = cleanPath.split(RegExp(r'[/\\]')).last;
    final track = TrackItem(
      id: 'loc_${cleanPath.toLowerCase()}',
      title: (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : fallbackTitle,
      artist: (artist?.trim().isNotEmpty ?? false)
          ? artist!.trim()
          : 'Local Audio',
      album: 'LOCAL',
      durationSecs: BigInt.zero,
      pathOrUrl: cleanPath,
      source: TrackSource.local,
    );
    await playTrack(track);
  }

  Future<void> nextTrack() async {
    if (!rustReady) return;
    try {
      snapshot = await rust.audioNextTrack();
      await _syncDiscordRpc();
    } catch (e) {
      statusNotice = e.toString();
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> prevTrack() async {
    if (!rustReady) return;
    try {
      snapshot = await rust.audioPrevTrack();
      await _syncDiscordRpc();
    } catch (e) {
      statusNotice = e.toString();
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> seekTo(int positionSecs) async {
    final clamped = positionSecs < 0 ? 0 : positionSecs;
    if (rustReady) {
      snapshot = await rust.audioSeek(positionSecs: BigInt.from(clamped));
    } else {
      snapshot = _copySnapshot(positionSec: clamped.toDouble());
    }
    notifyListeners();
  }

  Future<void> toggleFavorite(TrackItem track) async {
    if (!rustReady) {
      if (favoriteIds.contains(track.id)) {
        favoriteIds.remove(track.id);
        favorites = favorites.where((t) => t.id != track.id).toList();
      } else {
        favoriteIds.add(track.id);
        favorites = [track, ...favorites];
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryToggleFavorite(track: track);
      await loadLibrary();
    } catch (e) {
      statusNotice = 'Lỗi lưu Yêu thích: $e';
      notifyListeners();
    }
  }

  Future<void> toggleCurrentTrackFavorite() async {
    if (!snapshot.hasTrack) return;
    final track = TrackItem(
      id: snapshot.trackId,
      title: snapshot.title,
      artist: snapshot.artist,
      album: snapshot.source.toUpperCase(),
      durationSecs: snapshot.durationSec,
      pathOrUrl: snapshot.path,
      coverArt: snapshot.coverArt,
      source: switch (snapshot.source) {
        'audius' => TrackSource.audius,
        'soundcloud' => TrackSource.soundCloud,
        'local' => TrackSource.local,
        'catalog' => TrackSource.catalog,
        _ => TrackSource.youTube,
      },
    );
    await toggleFavorite(track);
  }

  Future<void> scanLocalFolder(String dirPath) async {
    final clean = dirPath.trim().replaceAll('"', '');
    if (clean.isEmpty) {
      statusNotice = 'Nhập đường dẫn thư mục chứa nhạc trên máy.';
      notifyListeners();
      return;
    }
    localFolderPath = clean;
    if (!rustReady) {
      localTracks = [
        TrackItem(
          id: 'loc_demo_flac',
          title: 'Nightcall (Lossless Demo)',
          artist: 'Kavinsky',
          album: 'FLAC',
          durationSecs: BigInt.from(258),
          pathOrUrl: '$clean\\Kavinsky - Nightcall.flac',
          source: TrackSource.local,
          fileSizeBytes: BigInt.from(31457280),
        ),
      ];
      notifyListeners();
      return;
    }

    try {
      localTracks = await rust.libraryScanFolder(dirPath: clean);
      statusNotice = 'Đã quét thấy ${localTracks.length} bài nhạc local.';
    } catch (e) {
      statusNotice = 'Lỗi quét thư mục: $e';
    }
    notifyListeners();
  }

  Future<void> togglePause() async {
    if (rustReady) {
      snapshot = await rust.audioTogglePause();
      await _syncDiscordRpc();
    } else if (snapshot.hasTrack) {
      snapshot = _copySnapshot(isPlaying: !snapshot.isPlaying);
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> stopPlayback() async {
    playerBarOpen = false;
    if (rustReady) {
      snapshot = await rust.audioStop();
      if (discordRpcEnabled) {
        await rust.discordClearPresence();
      }
    } else {
      snapshot = _copySnapshot(
        isPlaying: false,
        hasTrack: false,
        trackId: '',
        title: '',
        artist: '',
        source: '',
        path: '',
        positionSec: 0,
        durationSec: BigInt.zero,
      );
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    if (rustReady) {
      snapshot = await rust.audioSetVolume(volume: clamped);
    } else {
      snapshot = _copySnapshot(volume: clamped);
    }
    notifyListeners();
  }

  Future<void> setQuickEq({
    required bool enabled,
    required double bassDb,
    required double midDb,
    required double trebleDb,
  }) async {
    if (rustReady) {
      snapshot = await rust.audioSetQuickEq(
        enabled: enabled,
        bassDb: bassDb,
        midDb: midDb,
        trebleDb: trebleDb,
      );
    } else {
      snapshot = _copySnapshot(
        eqEnabled: enabled,
        bassDb: bassDb,
        midDb: midDb,
        trebleDb: trebleDb,
      );
    }
    notifyListeners();
  }

  Future<void> resetEq() async {
    if (rustReady) {
      snapshot = await rust.audioResetEq();
    } else {
      snapshot = _copySnapshot(
        vocalCut: false,
        eqBands: Float32List(10),
        bassDb: 0,
        midDb: 0,
        trebleDb: 0,
      );
    }
    notifyListeners();
  }

  Future<void> loadEqPresets() async {
    if (rustReady) {
      try {
        eqPresets = await rust.getEqPresets();
        notifyListeners();
        return;
      } catch (_) {}
    }
    eqPresets = [
      EqPresetDto(id: 'flat', label: 'Flat', gains: Float32List(10)),
      EqPresetDto(
        id: 'bass_boost',
        label: 'Bass Boost',
        gains: Float32List.fromList([6, 5, 3, 1, 0, 0, 0, 1, 1, 0]),
      ),
      EqPresetDto(
        id: 'vocal',
        label: 'Vocal',
        gains: Float32List.fromList([-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
      ),
      EqPresetDto(
        id: 'acoustic',
        label: 'Acoustic',
        gains: Float32List.fromList([3, 2, 1, 1, 2, 1, 2, 3, 2, 1]),
      ),
      EqPresetDto(
        id: 'electronic',
        label: 'Electronic',
        gains: Float32List.fromList([5, 4, 1, -1, 0, 2, 3, 4, 4, 3]),
      ),
      EqPresetDto(
        id: 'studio',
        label: 'Studio',
        gains: Float32List.fromList([1, 1, 0, 0, 1, 1, 2, 2, 1, 1]),
      ),
      EqPresetDto(
        id: 'rock',
        label: 'Rock',
        gains: Float32List.fromList([4, 3, 1, -1, -1, 1, 3, 4, 4, 3]),
      ),
      EqPresetDto(
        id: 'late_night',
        label: 'Late Night',
        gains: Float32List.fromList([3, 2, 0, 0, -1, -1, 0, 1, 2, 1]),
      ),
    ];
    notifyListeners();
  }

  Future<void> setEq10Bands({
    required bool enabled,
    required List<double> gains,
    required bool vocalCut,
  }) async {
    final normalized = List<double>.generate(
      10,
      (i) => i < gains.length ? gains[i].clamp(-12.0, 12.0) : 0.0,
    );
    if (rustReady) {
      snapshot = await rust.audioSetEq10Bands(
        enabled: enabled,
        gains: normalized,
        vocalCut: vocalCut,
      );
    } else {
      final bass = (normalized[0] + normalized[1] + normalized[2]) / 3.0;
      final mid =
          (normalized[3] + normalized[4] + normalized[5] + normalized[6]) / 4.0;
      final treble = (normalized[7] + normalized[8] + normalized[9]) / 3.0;
      snapshot = _copySnapshot(
        eqEnabled: enabled,
        vocalCut: vocalCut,
        eqBands: Float32List.fromList(normalized),
        bassDb: bass,
        midDb: mid,
        trebleDb: treble,
      );
    }
    notifyListeners();
  }

  Future<void> applyEqPreset(EqPresetDto preset) async {
    await setEq10Bands(
      enabled: true,
      gains: preset.gains.map((v) => v.toDouble()).toList(),
      vocalCut: snapshot.vocalCut,
    );
  }

  Future<void> loadQueue() async {
    if (rustReady) {
      try {
        queue = await rust.audioGetQueue();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= queue.length) return;
    if (rustReady) {
      snapshot = await rust.audioRemoveFromQueue(index: index);
      queue = await rust.audioGetQueue();
    } else {
      final updated = List<TrackItem>.from(queue)..removeAt(index);
      queue = updated;
      snapshot = _copySnapshot(
        queueLen: updated.length,
        queueIndex: updated.isEmpty
            ? 0
            : snapshot.queueIndex.clamp(0, updated.length - 1),
      );
    }
    notifyListeners();
  }

  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    await playTrack(queue[index], queue: queue);
  }

  Future<void> cycleRepeatMode() async {
    if (rustReady) {
      snapshot = await rust.audioCycleRepeatMode();
    } else {
      final next = switch (snapshot.repeatMode) {
        'all' => 'one',
        'one' => 'off',
        _ => 'all',
      };
      snapshot = _copySnapshot(repeatMode: next);
    }
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    if (rustReady) {
      snapshot = await rust.audioToggleShuffle();
    } else {
      snapshot = _copySnapshot(shuffle: !snapshot.shuffle);
    }
    notifyListeners();
  }

  void setSleepDurationMinutes(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    final clamped = minutes.clamp(1, 1440);
    sleepMode = SleepTimerMode.duration;
    sleepEndsAt = DateTime.now().add(Duration(minutes: clamped));
    _sleepTimer = Timer(Duration(minutes: clamped), () {
      stopPlayback();
      cancelSleepTimer();
    });
    notifyListeners();
  }

  void setSleepCustom(int hours, int minutes) {
    final total = hours * 60 + minutes;
    if (total <= 0) {
      cancelSleepTimer();
      return;
    }
    setSleepDurationMinutes(total);
  }

  void setSleepMode(SleepTimerMode mode) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepMode = mode;
    _lastPolledTrackId = snapshot.trackId;
    _lastPolledQueueIndex = snapshot.queueIndex;
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepMode = SleepTimerMode.off;
    notifyListeners();
  }

  Future<void> loadRecap() async {
    if (rustReady) {
      try {
        recap = await rust.getSpytifyRecap(albumsCount: albums.length);
        notifyListeners();
        return;
      } catch (_) {}
    }
    recap = RecapSummaryDto(
      totalPlays: history.length,
      estimatedMinutes: BigInt.from(history.length * 3),
      favoritesCount: favorites.length,
      albumsCount: albums.length,
      vibeLabel: history.isEmpty ? 'Stealth Explorer' : 'Night Signal Listener',
      topArtists: history.isEmpty
          ? const []
          : [
              RecapArtistDto(
                name: history.first.artist,
                plays: 1,
                percent: 100,
              ),
            ],
      topTracks: history
          .take(5)
          .map(
            (t) => RecapTrackDto(
              id: t.id,
              title: t.title,
              artist: t.artist,
              plays: 1,
            ),
          )
          .toList(),
    );
    notifyListeners();
  }

  // --- Chặng 4: Albums, Playlist Import, Offline Download & Updater ---
  Future<void> loadAlbums() async {
    if (!rustReady) {
      notifyListeners();
      return;
    }
    try {
      albums = await rust.libraryAlbumList();
      if (selectedAlbumId != null) {
        selectedAlbumTracks = await rust.libraryAlbumGetTracks(
          albumId: selectedAlbumId!,
        );
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> createAlbum(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (!rustReady) {
      final id = 'alb_${DateTime.now().millisecondsSinceEpoch}';
      albums = [
        AlbumSummary(
          id: id,
          name: clean,
          trackCount: 0,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
        ...albums,
      ];
      _mockAlbumTracks[id] = [];
      selectedAlbumId = id;
      selectedAlbumTracks = [];
      notifyListeners();
      return;
    }
    try {
      final created = await rust.libraryAlbumCreate(name: clean);
      selectedAlbumId = created.id;
      await loadAlbums();
    } catch (e) {
      statusNotice = 'Lỗi tạo Album: $e';
      notifyListeners();
    }
  }

  Future<void> deleteAlbum(String albumId) async {
    if (!rustReady) {
      albums = albums.where((a) => a.id != albumId).toList();
      _mockAlbumTracks.remove(albumId);
      if (selectedAlbumId == albumId) {
        selectedAlbumId = null;
        selectedAlbumTracks = [];
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryAlbumDelete(albumId: albumId);
      if (selectedAlbumId == albumId) {
        selectedAlbumId = null;
        selectedAlbumTracks = [];
      }
      await loadAlbums();
    } catch (e) {
      statusNotice = 'Lỗi xóa Album: $e';
      notifyListeners();
    }
  }

  Future<void> setAlbumCover(String albumId, String? coverPath) async {
    if (!rustReady) {
      albums = albums
          .map(
            (a) => a.id == albumId
                ? AlbumSummary(
                    id: a.id,
                    name: a.name,
                    coverArt: coverPath,
                    trackCount: a.trackCount,
                    createdAt: a.createdAt,
                  )
                : a,
          )
          .toList();
      notifyListeners();
      return;
    }
    try {
      final updated = await rust.libraryAlbumSetCover(
        albumId: albumId,
        coverArt: coverPath,
      );
      albums = albums.map((a) => a.id == updated.id ? updated : a).toList();
      statusNotice = 'Đã cập nhật ảnh bìa album.';
    } catch (e) {
      statusNotice = 'Không cập nhật được ảnh bìa album: $e';
    }
    notifyListeners();
  }

  Future<void> openAlbum(String albumId) async {
    selectedAlbumId = albumId;
    if (!rustReady) {
      selectedAlbumTracks = List<TrackItem>.from(
        _mockAlbumTracks[albumId] ?? [],
      );
      notifyListeners();
      return;
    }
    try {
      selectedAlbumTracks = await rust.libraryAlbumGetTracks(albumId: albumId);
    } catch (e) {
      statusNotice = 'Không mở được Album: $e';
    }
    notifyListeners();
  }

  Future<void> addTrackToAlbum(String albumId, TrackItem track) async {
    if (!rustReady) {
      final list = _mockAlbumTracks.putIfAbsent(albumId, () => []);
      if (!list.any((t) => t.id == track.id)) {
        list.add(track);
      }
      albums = albums
          .map(
            (a) => a.id == albumId
                ? AlbumSummary(
                    id: a.id,
                    name: a.name,
                    coverArt: a.coverArt ?? track.coverArt,
                    trackCount: list.length,
                    createdAt: a.createdAt,
                  )
                : a,
          )
          .toList();
      if (selectedAlbumId == albumId) {
        selectedAlbumTracks = List<TrackItem>.from(list);
      }
      statusNotice = 'Đã thêm "${track.title}" vào Album.';
      notifyListeners();
      return;
    }
    try {
      await rust.libraryAlbumAddTrack(albumId: albumId, track: track);
      statusNotice = 'Đã thêm "${track.title}" vào Album.';
      await loadAlbums();
    } catch (e) {
      statusNotice = 'Lỗi thêm vào Album: $e';
      notifyListeners();
    }
  }

  Future<void> removeTrackFromAlbum(String albumId, String trackId) async {
    if (!rustReady) {
      final list = _mockAlbumTracks[albumId];
      list?.removeWhere((t) => t.id == trackId);
      if (selectedAlbumId == albumId) {
        selectedAlbumTracks = List<TrackItem>.from(list ?? []);
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryAlbumRemoveTrack(albumId: albumId, trackId: trackId);
      await loadAlbums();
    } catch (_) {}
  }

  Future<void> importPlaylistUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) {
      statusNotice =
          'Dán link playlist YouTube, Spotify, SoundCloud hoặc Audius.';
      notifyListeners();
      return;
    }
    if (!rustReady) {
      await createAlbum('Imported Playlist');
      if (selectedAlbumId != null) {
        await addTrackToAlbum(
          selectedAlbumId!,
          TrackItem(
            id: 'yt_imp1',
            title: 'Resonance (Imported)',
            artist: 'HOME',
            album: 'Imported',
            durationSecs: BigInt.from(212),
            pathOrUrl: '8GW6sLrK40k',
            source: TrackSource.youTube,
          ),
        );
      }
      statusNotice = 'Đã nhập playlist vào Album mới.';
      notifyListeners();
      return;
    }
    statusNotice = 'Đang nhập playlist từ "$clean"...';
    notifyListeners();
    try {
      final res = await rust.importExternalPlaylist(url: clean);
      final alb = await rust.libraryAlbumCreate(name: res.title);
      for (final t in res.tracks) {
        await rust.libraryAlbumAddTrack(albumId: alb.id, track: t);
      }
      selectedAlbumId = alb.id;
      await loadAlbums();
      statusNotice = 'Đã nhập ${res.tracks.length} bài từ ${res.provider}.';
    } catch (e) {
      statusNotice = 'Lỗi nhập playlist: $e';
      notifyListeners();
    }
  }

  Future<void> downloadTrackOffline(TrackItem track) async {
    if (!rustReady) {
      statusNotice = 'Đã mô phỏng tải offline "${track.title}".';
      notifyListeners();
      return;
    }
    statusNotice = 'Đang tải offline "${track.title}"...';
    notifyListeners();
    try {
      final saved = await rust.downloadTrackOffline(track: track);
      localTracks = [saved, ...localTracks.where((t) => t.id != saved.id)];
      statusNotice = 'Đã lưu offline: ${saved.pathOrUrl}';
    } catch (e) {
      statusNotice = 'Tải offline thất bại: $e';
    }
    notifyListeners();
  }

  Future<void> checkForUpdate({bool forceRepair = false}) async {
    updateChecking = true;
    notifyListeners();
    if (!rustReady) {
      updateInfo = ReleaseInfoDto(
        tagName: 'v1.5.8',
        latestVersion: '1.5.8',
        currentVersion: coreInfo?.version ?? '0.1.0',
        hasUpdate: false,
        notes: 'Bản tham chiếu Spytify v1.5.8 ổn định (Liquid Glass + Visualizer HiDPI).',
        releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
      );
      updateChecking = false;
      statusNotice = forceRepair
          ? 'Repair App: đã kiểm tra gói cài đặt mới nhất (v1.5.8).'
          : 'Đang ở phiên bản đồng bộ v1.5.8.';
      notifyListeners();
      return;
    }
    try {
      updateInfo = forceRepair
          ? await rust.updaterRepairApp()
          : await rust.updaterCheckForUpdate();
      statusNotice = forceRepair
          ? 'Repair App: sẵn sàng bản ${updateInfo!.tagName}.'
          : (updateInfo!.hasUpdate
                ? 'Có bản cập nhật mới: ${updateInfo!.tagName}'
                : 'Đang dùng bản mới nhất (${updateInfo!.tagName}).');
    } catch (e) {
      statusNotice = 'Lỗi kiểm tra cập nhật: $e';
    } finally {
      updateChecking = false;
      notifyListeners();
    }
  }

  // --- Chặng 5: Cloud Auth (DPAPI), SpyJam & Christmas Snow ---
  Future<bool> signIn({required String email, required String password}) async {
    authLoading = true;
    statusNotice = null;
    notifyListeners();
    if (!rustReady) {
      authSession = AuthSessionDto(
        userId: 'demo_user',
        email: email.trim(),
        displayName: email.trim().split('@').first,
        authenticated: true,
      );
      authLoading = false;
      statusNotice = 'Đã đăng nhập (Preview mode).';
      notifyListeners();
      return true;
    }
    try {
      authSession = await rust.authSignIn(email: email, password: password);
      statusNotice = 'Đăng nhập thành công (${authSession.displayName}).';
      authLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      statusNotice = e.toString();
      authLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    authLoading = true;
    statusNotice = null;
    notifyListeners();
    if (!rustReady) {
      return signIn(email: email, password: password);
    }
    try {
      authSession = await rust.authSignUp(
        email: email,
        password: password,
        displayName: displayName,
      );
      statusNotice = authSession.authenticated
          ? 'Đăng ký thành công!'
          : 'Đã gửi xác nhận tới $email.';
      authLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      statusNotice = e.toString();
      authLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> signOut() async {
    if (rustReady) {
      authSession = await rust.authSignOut();
    } else {
      authSession = const AuthSessionDto(
        userId: '',
        email: '',
        displayName: '',
        authenticated: false,
      );
    }
    accountPaused = false;
    statusNotice = 'Đã đăng xuất và xóa token DPAPI.';
    notifyListeners();
  }

  void signInLocalDemo() {
    authSession = const AuthSessionDto(
      userId: 'local_demo_minhanh',
      email: 'minhanh@spytify.stream',
      displayName: 'Minh Anh',
      authenticated: true,
    );
    accountPaused = false;
    statusNotice = null;
    notifyListeners();
  }

  Future<void> syncFavoritesToCloud() async {
    if (!rustReady) {
      statusNotice = 'Đã đồng bộ ${favorites.length} bài yêu thích (Preview).';
      notifyListeners();
      return;
    }
    try {
      final count = await rust.authSyncFavorites();
      statusNotice = 'Đã đồng bộ $count bài yêu thích lên Spytify Cloud.';
    } catch (e) {
      statusNotice = 'Lỗi đồng bộ: $e';
    }
    notifyListeners();
  }

  void togglePauseAccount() {
    accountPaused = !accountPaused;
    statusNotice = accountPaused
        ? 'Đã tạm dừng trạng thái tài khoản cục bộ.'
        : 'Đã kích hoạt lại tài khoản.';
    notifyListeners();
  }

  Future<bool> createSpyJamServer({
    required String name,
    required String iconText,
  }) async {
    if (rustReady) {
      statusNotice = 'Cần backend SpyJam để tạo server mới.';
      notifyListeners();
      return false;
    }
    final cleanName = name.trim().isEmpty ? 'Server mới' : name.trim();
    final icon = iconText.trim().isEmpty ? '💬' : iconText.trim();
    final id = 'srv_local_${DateTime.now().millisecondsSinceEpoch}';
    spyServers = [
      ...spyServers,
      SpyJamServerDto(id: id, name: cleanName, iconText: icon),
    ];
    activeServerId = id;
    await selectServer(id);
    statusNotice = 'Đã tạo server $cleanName (Preview).';
    notifyListeners();
    return true;
  }

  void updateSpyJamServerSettings({
    required String serverId,
    required String name,
    required String iconText,
    required String description,
    required int memberLimit,
    required String accent,
    required String nickname,
    required bool allowInvites,
  }) {
    final cleanName = name.trim().isEmpty ? 'Server' : name.trim();
    final cleanIcon = iconText.trim().isEmpty ? '🎧' : iconText.trim();
    spyServers = spyServers
        .map(
          (s) => s.id == serverId
              ? SpyJamServerDto(id: s.id, name: cleanName, iconText: cleanIcon)
              : s,
        )
        .toList();
    spyServerDescriptions[serverId] = description.trim();
    spyServerAccents[serverId] = accent;
    spyServerMemberLimits[serverId] = memberLimit;
    spyServerNicknames[serverId] = nickname.trim();
    spyServerAllowInvites[serverId] = allowInvites;
    statusNotice = 'Đã cập nhật cài đặt máy chủ.';
    notifyListeners();
  }

  Future<void> loadSpyJam() async {
    if (!rustReady) {
      if (spyServers.isEmpty) {
        spyServers = const [
          SpyJamServerDto(
            id: 'srv_lofi',
            name: 'Lofi Chill Hub',
            iconText: '☕',
          ),
          SpyJamServerDto(
            id: 'srv_community',
            name: 'Cộng đồng Spytify',
            iconText: '🎧',
          ),
        ];
      }
      activeServerId ??= spyServers.first.id;
      if (spyChannels.isEmpty || spyChannels.first.serverId != activeServerId) {
        final serverId = activeServerId!;
        spyMessages = [];
        spyChannels = activeServerId == 'srv_community'
            ? [
                SpyJamChannelDto(
                  id: '${serverId}_chao_mung',
                  serverId: serverId,
                  name: 'chào-mừng',
                  kind: 'text',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_tro_chuyen_chung',
                  serverId: serverId,
                  name: 'trò-chuyện-chung',
                  kind: 'text',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_chia_se_nhac',
                  serverId: serverId,
                  name: 'chia-sẻ-nhạc',
                  kind: 'text',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_phong_nghe',
                  serverId: serverId,
                  name: 'Phòng Nghe Nhạc & Giao Lưu',
                  kind: 'voice',
                ),
              ]
            : [
                SpyJamChannelDto(
                  id: '${serverId}_chill_chat',
                  serverId: serverId,
                  name: 'chill-chat',
                  kind: 'text',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_nhac_hay',
                  serverId: serverId,
                  name: 'nhạc-hay',
                  kind: 'text',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_study',
                  serverId: serverId,
                  name: 'Phòng Học Tập & Chill',
                  kind: 'voice',
                ),
                SpyJamChannelDto(
                  id: '${serverId}_lounge',
                  serverId: serverId,
                  name: 'Lounge',
                  kind: 'voice',
                ),
              ];
      }
      if (activeChannelId == null ||
          !spyChannels.any((ch) => ch.id == activeChannelId)) {
        activeChannelId = spyChannels.first.id;
      }
      if (spyMessages.isEmpty) {
        if (activeServerId == 'srv_community') {
          spyMessages = [
            SpyJamMessageDto(
              id: 'comm_welcome',
              channelId: activeChannelId!,
              senderName: 'Spytify Administration',
              body:
                  'Chào mừng bạn đến với Cộng đồng Spytify!\n\n'
                  'Cảm ơn bạn thật nhiều vì đã tải xuống, tin tưởng và sử dụng Spytify để nghe nhạc mỗi ngày ❤️\n'
                  'Mỗi lượt cài đặt, góp ý sửa lỗi hay chia sẻ một bài hát từ bạn đều là động lực rất lớn giúp mình tiếp tục cải thiện ứng dụng tốt hơn từng bản cập nhật.\n\n'
                  'Tại đây bạn có thể:\n'
                  '• Ghé #trò-chuyện-chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới\n'
                  '• Ghé #chia-sẻ-nhạc để giới thiệu bài hát/album tâm đắc hoặc mở nhạc cùng nhau qua /p\n'
                  '• Vào Phòng Nghe Nhạc & Giao Lưu nếu muốn nghe nhạc chung theo thời gian thực\n\n'
                  '💡 Lưu ý nhỏ: Đây hoàn toàn là một máy chủ Spy Jam bình thường dành cho cộng đồng — nếu bạn thích không gian riêng tư hơn, bạn có thể bấm "Rời máy chủ" bất kỳ lúc nào và app sẽ không tự động thêm lại đâu nhé.\n\n'
                  '— Thank you so much for using Spytify! Enjoy your music — you can freely leave this server anytime if you prefer. —',
              reactions: const ['❤️ 2'],
              sharedAlbumCount: 0,
              createdAt: '12:46 PM',
            ),
          ];
        } else {
          spyMessages = [
            SpyJamMessageDto(
              id: 'm1',
              channelId: activeChannelId!,
              senderName: 'Minh Anh',
              body: 'Chào cả nhà, hôm nay mọi người đang nghe gì vậy?',
              reactions: const ['❤️ 2'],
              sharedAlbumCount: 0,
              createdAt: '10:00 AM',
            ),
            SpyJamMessageDto(
              id: 'm2',
              channelId: activeChannelId!,
              senderName: 'Mai Linh',
              body: 'Mình đang cày lại album mới, chill lắm luôn ☕',
              reactions: const [],
              sharedAlbumCount: 0,
              createdAt: '10:03 AM',
            ),
            SpyJamMessageDto(
              id: 'm3',
              channelId: activeChannelId!,
              senderName: 'Tuấn',
              body: 'Cho mình xin vài playlist lofi để code buổi tối với!',
              replyPreview:
                  'Mai Linh: Mình đang cày lại album mới, chill lắm luôn ☕',
              reactions: const ['🔥 2'],
              sharedAlbumCount: 0,
              createdAt: '10:06 AM',
            ),
            SpyJamMessageDto(
              id: 'm4',
              channelId: activeChannelId!,
              senderName: 'Linh',
              body: 'Mình vừa tạo phòng Học Tập & Chill, vào nghe chung không?',
              reactions: const ['🔥 2'],
              sharedAlbumCount: 0,
              createdAt: '10:12 AM',
            ),
            SpyJamMessageDto(
              id: 'm5',
              channelId: activeChannelId!,
              senderName: 'Minh Anh',
              body: 'Nghe hay quá! Mình vào phòng ngay đây 🎧',
              reactions: const [],
              sharedAlbumCount: 0,
              createdAt: '10:37 AM',
            ),
            SpyJamMessageDto(
              id: 'm6',
              channelId: activeChannelId!,
              senderName: 'Tuấn',
              body: 'Đã vào phòng thoại ✅',
              reactions: const [],
              sharedAlbumCount: 0,
              createdAt: '10:53 AM',
            ),
          ];
        }
      }
      notifyListeners();
      return;
    }
    try {
      spyServers = await rust.spyjamFetchServers();
      if (spyServers.isNotEmpty) {
        activeServerId ??= spyServers.first.id;
        await selectServer(activeServerId!);
      }
    } catch (e) {
      statusNotice = 'Lỗi tải SpyJam: $e';
    }
    notifyListeners();
  }

  Future<void> selectServer(String serverId) async {
    activeServerId = serverId;
    if (!rustReady) {
      await loadSpyJam();
      return;
    }
    spyChannels = await rust.spyjamFetchChannels(serverId: serverId);
    if (spyChannels.isNotEmpty) {
      await selectChannel(spyChannels.first.id);
    }
    notifyListeners();
  }

  Future<void> selectChannel(String channelId) async {
    activeChannelId = channelId;
    if (rustReady) {
      spyMessages = await rust.spyjamFetchMessages(channelId: channelId);
    }
    notifyListeners();
  }

  Future<void> sendSpyJamMessage(
    String body, {
    String? replyToId,
    String? replyPreview,
    String? sharedAlbumTitle,
    int sharedAlbumCount = 0,
  }) async {
    final clean = body.trim();
    final chId = activeChannelId ?? 'srv_spytify_general';
    if (clean.isEmpty &&
        (sharedAlbumTitle == null || sharedAlbumTitle.isEmpty)) {
      return;
    }
    if (!rustReady) {
      spyMessages = [
        ...spyMessages,
        SpyJamMessageDto(
          id: 'm_${DateTime.now().millisecondsSinceEpoch}',
          channelId: chId,
          senderName: authSession.authenticated
              ? authSession.displayName
              : 'Bạn',
          body: clean,
          replyToId: replyToId,
          replyPreview: replyPreview,
          reactions: const [],
          sharedAlbumTitle: sharedAlbumTitle,
          sharedAlbumCount: sharedAlbumCount,
          createdAt: 'Vừa xong',
        ),
      ];
      notifyListeners();
      return;
    }
    try {
      final sent = await rust.spyjamSendMessage(
        channelId: chId,
        body: clean,
        replyToId: replyToId,
        replyPreview: replyPreview,
        sharedAlbumTitle: sharedAlbumTitle,
        sharedAlbumCount: sharedAlbumCount,
      );
      spyMessages = [...spyMessages, sent];
    } catch (e) {
      statusNotice = 'Lỗi gửi tin nhắn: $e';
    }
    notifyListeners();
  }

  void toggleVoiceCall({String roomName = 'Phòng thoại Jam'}) {
    if (inVoiceCall) {
      inVoiceCall = false;
      voiceRoomName = '';
      micMuted = false;
    } else {
      inVoiceCall = true;
      voiceRoomName = roomName;
    }
    notifyListeners();
  }

  void toggleMicMute() {
    micMuted = !micMuted;
    notifyListeners();
  }

  void setSnowEnabled(bool enabled) {
    if (snowEnabled == enabled) return;
    snowEnabled = enabled;
    _persistSettings();
    notifyListeners();
  }

  void setSnowMeltEnabled(bool enabled) {
    if (snowMeltEnabled == enabled) return;
    snowMeltEnabled = enabled;
    _persistSettings();
    notifyListeners();
  }

  void setLocale(String code) {
    final next = code == 'en' ? 'en' : 'vi';
    if (locale == next) return;
    locale = next;
    _persistSettings();
    notifyListeners();
  }

  Future<void> toggleMute() async {
    if (snapshot.volume > 0.01) {
      _preMuteVolume = snapshot.volume;
      await setVolume(0.0);
    } else {
      await setVolume(_preMuteVolume > 0.05 ? _preMuteVolume : 0.8);
    }
  }

  Future<void> loadSmartDj(String mood) async {
    selectedMood = mood;
    smartDjLoading = true;
    notifyListeners();

    final query = switch (mood) {
      'US-UK' => 'top pop hits 2025 audio',
      'Synthwave' => 'kavinsky nightcall synthwave outrun',
      'Lo-fi Chill' => 'lofi chill beats study',
      'Gaming' => 'phonk gaming electronic mix',
      'Acoustic' => 'acoustic guitar chill cover',
      _ => 'vpop chill remix 2025',
    };

    if (!rustReady) {
      smartDjTracks = [
        TrackItem(
          id: 'dj_${mood}_1',
          title: '$mood Signal Mix',
          artist: 'Spytify Smart DJ',
          album: mood,
          durationSecs: BigInt.from(218),
          pathOrUrl: 'mock_dj_1',
          source: TrackSource.youTube,
        ),
        TrackItem(
          id: 'dj_${mood}_2',
          title: 'Midnight Telemetry ($mood)',
          artist: 'Audius 320K',
          album: mood,
          durationSecs: BigInt.from(195),
          pathOrUrl: 'https://api.audius.co/v1/tracks/mock_dj/stream',
          source: TrackSource.audius,
        ),
      ];
      smartDjLoading = false;
      notifyListeners();
      return;
    }

    try {
      final raw = await rust.searchTracks(query: query, sourceFilter: 'all');
      smartDjTracks = raw.take(12).map(searchResultToTrackItem).toList();
    } catch (_) {
      smartDjTracks = [];
    } finally {
      smartDjLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadLyricsForCurrentTrack() async {
    if (!snapshot.hasTrack) {
      currentLyrics = null;
      notifyListeners();
      return;
    }
    lyricsLoading = true;
    notifyListeners();

    if (!rustReady) {
      currentLyrics = LyricsDataDto(
        synced: true,
        lines: const [
          LyricLineDto(timeSecs: 0, text: 'I am giving you a night call...'),
          LyricLineDto(timeSecs: 8, text: 'To tell you how I feel'),
          LyricLineDto(
            timeSecs: 16,
            text: 'We will go all, all, all night long',
          ),
        ],
        plainText: 'I am giving you a night call to tell you how I feel.',
        source: 'Preview Lyrics',
      );
      lyricsLoading = false;
      notifyListeners();
      return;
    }

    try {
      currentLyrics = await rust.fetchTrackLyrics(
        title: snapshot.title,
        artist: snapshot.artist,
        durationSecs: snapshot.durationSec > BigInt.zero
            ? snapshot.durationSec
            : null,
      );
    } catch (e) {
      currentLyrics = null;
      statusNotice = e.toString();
    } finally {
      lyricsLoading = false;
      notifyListeners();
    }
  }

  Future<void> generateTotp() async {
    final label = authSession.email.isNotEmpty ? authSession.email : '@ferrum';
    if (!rustReady) {
      totpSecret = 'GEZDGNBVGY3TQOJQ';
      totpUri =
          'otpauth://totp/Spytify:$label?secret=$totpSecret&issuer=Spytify';
      totpVerified = null;
      notifyListeners();
      return;
    }
    final (sec, uri) = await rust.totpGenerateSecret(accountLabel: label);
    totpSecret = sec;
    totpUri = uri;
    totpVerified = null;
    notifyListeners();
  }

  Future<void> verifyTotp(String code) async {
    final sec = totpSecret;
    if (sec == null || sec.isEmpty) return;
    if (!rustReady) {
      totpVerified = code.trim().length == 6;
      notifyListeners();
      return;
    }
    totpVerified = await rust.totpVerifyCode(secret: sec, code: code.trim());
    notifyListeners();
  }

  Future<void> setDiscordRpc(bool enabled, String clientId) async {
    discordRpcEnabled = enabled;
    if (clientId.trim().isNotEmpty) {
      discordClientId = clientId.trim();
    }
    if (rustReady) {
      if (enabled && snapshot.hasTrack) {
        await _syncDiscordRpc();
      } else {
        await rust.discordClearPresence();
      }
    }
    _persistSettings();
    notifyListeners();
  }

  void setCrossfadeSecs(int secs) {
    final clamped = secs.clamp(0, 12);
    if (crossfadeSecs == clamped) return;
    crossfadeSecs = clamped;
    if (rustReady) {
      unawaited(rust.audioSetCrossfade(secs: clamped));
    }
    _persistSettings();
    notifyListeners();
  }

  void cycleCrossfadeSecs() {
    const steps = [0, 3, 6, 12];
    final idx = steps.indexOf(crossfadeSecs);
    final next = steps[(idx + 1) % steps.length];
    setCrossfadeSecs(next);
  }

  void setVisualizerStyle(String style) {
    final next = switch (style) {
      'dots' => 'dots',
      'ribbon' => 'ribbon',
      _ => 'bars',
    };
    if (visualizerStyle == next) return;
    visualizerStyle = next;
    _persistSettings();
    notifyListeners();
  }

  void cycleVisualizerStyle() {
    const order = ['bars', 'dots', 'ribbon'];
    final idx = order.indexOf(visualizerStyle);
    setVisualizerStyle(order[(idx + 1) % order.length]);
  }

  void toggleMiniPlayerMode() {
    miniPlayerMode = !miniPlayerMode;
    notifyListeners();
  }

  Future<void> toggleFloatingMiniPlayer() async {
    floatingMiniPlayer = !floatingMiniPlayer;
    notifyListeners();
    await Win32Bridge.setFloatingMiniPlayer(floatingMiniPlayer);
  }

  Future<void> startRemoteServer() async {
    if (!rustReady) {
      remoteRunning = true;
      remoteUrl = 'http://127.0.0.1:17890/?code=$remotePairingCode';
      notifyListeners();
      return;
    }
    try {
      final info = await rust.remoteStart(code: remotePairingCode);
      remoteRunning = info.running;
      remoteUrl = info.lanUrl;
      remotePairingCode = info.pairingCode;
      statusNotice = 'Đã bật LAN Remote: ${info.lanUrl}';
    } catch (e) {
      statusNotice = 'Lỗi bật LAN Remote: $e';
    }
    notifyListeners();
  }

  Future<void> stopRemoteServer() async {
    if (rustReady) {
      try {
        await rust.remoteStop();
      } catch (_) {}
    }
    remoteRunning = false;
    remoteUrl = 'https://www.spytify.stream/remote';
    notifyListeners();
  }

  void regenerateRemoteCode() {
    final code = 1000 + math.Random().nextInt(9000);
    remotePairingCode = 'SPY-$code';
    if (remoteRunning) {
      unawaited(startRemoteServer());
    } else {
      notifyListeners();
    }
  }

  void closeAlbum() {
    selectedAlbumId = null;
    selectedAlbumTracks = const [];
    notifyListeners();
  }

  void selectCatalogAlbum(String? albumId) {
    selectedCatalogAlbumId = albumId;
    notifyListeners();
  }

  Future<void> loadCatalog() async {
    catalogLoading = true;
    notifyListeners();
    if (!rustReady) {
      catalogOverview = CatalogOverviewDto(
        artistsCount: 4,
        albums: const [
          CatalogAlbumDto(
            id: 'cat_alb_mong_mo',
            title: 'Mộng Mơ',
            artist: 'Minh Anh',
            releaseYear: 2026,
            description: 'Ballad & Indie',
            trackCount: 4,
          ),
          CatalogAlbumDto(
            id: 'cat_alb_sg2am',
            title: 'Sài Gòn 2AM',
            artist: 'Neon Lofi',
            releaseYear: 2026,
            description: 'Lo-Fi & Chill',
            trackCount: 2,
          ),
          CatalogAlbumDto(
            id: 'cat_alb_may_troi',
            title: 'Mây Trôi',
            artist: 'Mây Lang Thang',
            releaseYear: 2025,
            description: 'Acoustic & Chill',
            trackCount: 2,
          ),
          CatalogAlbumDto(
            id: 'cat_alb_tam_su',
            title: 'Tâm Sự Tuổi 20',
            artist: 'Bảo Trâm',
            releaseYear: 2026,
            description: 'Indie Pop',
            trackCount: 2,
          ),
        ],
        tracks: [
          TrackItem(
            id: 'cat_t1',
            title: 'Mộng Mơ',
            artist: 'Minh Anh',
            album: 'Mộng Mơ',
            durationSecs: BigInt.from(214),
            pathOrUrl: 'mock_cat_1',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t2',
            title: 'Gió Mùa Về',
            artist: 'Minh Anh',
            album: 'Mộng Mơ',
            durationSecs: BigInt.from(198),
            pathOrUrl: 'mock_cat_2',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t3',
            title: 'Mùa Hè Cũ',
            artist: 'Minh Anh',
            album: 'Mộng Mơ',
            durationSecs: BigInt.from(205),
            pathOrUrl: 'mock_cat_3',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t4',
            title: 'Đêm Nay',
            artist: 'Minh Anh',
            album: 'Mộng Mơ',
            durationSecs: BigInt.from(187),
            pathOrUrl: 'mock_cat_4',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t5',
            title: 'Sài Gòn 2AM',
            artist: 'Neon Lofi',
            album: 'Sài Gòn 2AM',
            durationSecs: BigInt.from(210),
            pathOrUrl: 'mock_cat_5',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t6',
            title: 'Chuyến Xe Cuối',
            artist: 'Neon Lofi',
            album: 'Sài Gòn 2AM',
            durationSecs: BigInt.from(193),
            pathOrUrl: 'mock_cat_6',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t7',
            title: 'Mây Trôi',
            artist: 'Mây Lang Thang',
            album: 'Mây Trôi',
            durationSecs: BigInt.from(202),
            pathOrUrl: 'mock_cat_7',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t8',
            title: 'Nắng Sớm',
            artist: 'Mây Lang Thang',
            album: 'Mây Trôi',
            durationSecs: BigInt.from(176),
            pathOrUrl: 'mock_cat_8',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t9',
            title: 'Tâm Sự Tuổi 20',
            artist: 'Bảo Trâm',
            album: 'Tâm Sự Tuổi 20',
            durationSecs: BigInt.from(221),
            pathOrUrl: 'mock_cat_9',
            source: TrackSource.catalog,
          ),
          TrackItem(
            id: 'cat_t10',
            title: 'Thanh Xuân',
            artist: 'Bảo Trâm',
            album: 'Tâm Sự Tuổi 20',
            durationSecs: BigInt.from(184),
            pathOrUrl: 'mock_cat_10',
            source: TrackSource.catalog,
          ),
        ],
      );
      catalogLoading = false;
      notifyListeners();
      return;
    }

    try {
      catalogOverview = await rust.fetchCatalogOverview();
    } catch (_) {
    } finally {
      catalogLoading = false;
      notifyListeners();
    }
  }

  void _persistSettings() {
    if (!rustReady) return;
    unawaited(
      rust
          .saveAppSettings(
            settings: AppSettingsDto(
              themeMode: themeMode.name,
              accentId: accentPreset.id,
              performanceMode: profile.mode,
              locale: locale,
              volume: snapshot.volume,
              crossfadeSecs: crossfadeSecs,
              snowEnabled: snowEnabled,
              snowMeltEnabled: snowMeltEnabled,
              discordRpcEnabled: discordRpcEnabled,
              discordClientId: discordClientId,
              visualizerStyle: visualizerStyle,
            ),
          )
          .catchError((_) {}),
    );
  }

  Future<void> testDpapiStore() async {
    if (!rustReady) {
      dpapiStatus = 'Rust DLL chưa kết nối (test mode)';
      notifyListeners();
      return;
    }
    const key = 'ferrum_dpapi_selftest';
    const sample = 'spytify_v1.dpapi_verified_ok';
    try {
      await rust.secureStoreSet(key: key, value: sample);
      final readBack = await rust.secureStoreGet(key: key);
      await rust.secureStoreRemove(key: key);
      dpapiStatus = readBack == sample
          ? 'DPAPI Encrypt/Decrypt OK (%APPDATA%\\snutify\\secure-store.json)'
          : 'DPAPI mismatch';
    } catch (e) {
      dpapiStatus = 'Lỗi DPAPI: $e';
    }
    notifyListeners();
  }

  Future<void> _syncDiscordRpc() async {
    if (!rustReady || !discordRpcEnabled || !snapshot.hasTrack) return;
    final dur = snapshot.durationSec.toInt();
    final rem = dur > snapshot.positionSec.floor()
        ? BigInt.from(dur - snapshot.positionSec.floor())
        : null;
    try {
      await rust.discordUpdatePresence(
        clientId: discordClientId,
        details: snapshot.title,
        state: 'by ${snapshot.artist}',
        largeText: 'Spytify Ferrum',
        isPlaying: snapshot.isPlaying,
        remainingSecs: rem,
      );
    } catch (_) {}
  }

  void _syncPollingTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!rustReady ||
        !isAppVisible ||
        (!snapshot.isPlaying && !snapshot.isLoading)) {
      return;
    }
    final fps = profile.visualizerFps.clamp(30, 120);
    final intervalMs = (1000 / fps).round().clamp(8, 33);
    _pollTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) async {
      if (!isAppVisible) return;
      try {
        final next = await rust.audioSnapshot();
        final trackChanged =
            _lastPolledTrackId.isNotEmpty && next.trackId != _lastPolledTrackId;
        final wrappedAlbum =
            _lastPolledQueueIndex > 0 && next.queueIndex == 0 && trackChanged;
        _lastPolledTrackId = next.trackId;
        _lastPolledQueueIndex = next.queueIndex;
        snapshot = next;
        if (sleepMode == SleepTimerMode.endOfTrack &&
            (trackChanged || !next.isPlaying)) {
          await stopPlayback();
          cancelSleepTimer();
          return;
        }
        if (sleepMode == SleepTimerMode.endOfAlbum &&
            (wrappedAlbum || !next.isPlaying)) {
          await stopPlayback();
          cancelSleepTimer();
          return;
        }
        if (!next.isPlaying) {
          _syncPollingTimer();
        }
        notifyListeners();
      } catch (_) {}
    });
  }

  PlaybackSnapshot _copySnapshot({
    bool? isPlaying,
    bool? hasTrack,
    String? trackId,
    String? title,
    String? artist,
    String? source,
    String? path,
    String? coverArt,
    double? positionSec,
    BigInt? durationSec,
    double? volume,
    bool? eqEnabled,
    bool? vocalCut,
    Float32List? eqBands,
    double? bassDb,
    double? midDb,
    double? trebleDb,
    String? repeatMode,
    bool? shuffle,
    int? queueLen,
    int? queueIndex,
  }) {
    return PlaybackSnapshot(
      isPlaying: isPlaying ?? snapshot.isPlaying,
      isLoading: false,
      hasTrack: hasTrack ?? snapshot.hasTrack,
      trackId: trackId ?? snapshot.trackId,
      title: title ?? snapshot.title,
      artist: artist ?? snapshot.artist,
      source: source ?? snapshot.source,
      path: path ?? snapshot.path,
      coverArt: coverArt ?? snapshot.coverArt,
      positionSec: positionSec ?? snapshot.positionSec,
      durationSec: durationSec ?? snapshot.durationSec,
      volume: volume ?? snapshot.volume,
      eqEnabled: eqEnabled ?? snapshot.eqEnabled,
      vocalCut: vocalCut ?? snapshot.vocalCut,
      eqBands: eqBands ?? snapshot.eqBands,
      bassDb: bassDb ?? snapshot.bassDb,
      midDb: midDb ?? snapshot.midDb,
      trebleDb: trebleDb ?? snapshot.trebleDb,
      repeatMode: repeatMode ?? snapshot.repeatMode,
      shuffle: shuffle ?? snapshot.shuffle,
      queueLen: queueLen ?? snapshot.queueLen,
      queueIndex: queueIndex ?? snapshot.queueIndex,
      spectrumLevels: snapshot.spectrumLevels,
      lastError: snapshot.lastError,
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _sleepTimer?.cancel();
    super.dispose();
  }
}
