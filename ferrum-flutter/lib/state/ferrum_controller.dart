import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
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

enum MiniTheatreSize { small, medium, fullscreen }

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
  List<String> searchHistory = [];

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
  bool googleAuthPending = false;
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
  String? livekitServerUrl;
  String? livekitRoomToken;
  String livekitStatus = '';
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
  bool playerBarHidden = false;
  bool karaokeOpen = false;
  bool miniTheatreOpen = false;
  bool isLiveStream = false;
  MiniTheatreSize miniTheatreSize = MiniTheatreSize.small;
  String remotePairingCode = 'SPY-7492';
  bool remoteRunning = false;
  String remoteUrl = 'https://www.spytify.stream/remote';
  CatalogOverviewDto? catalogOverview;
  bool catalogLoading = false;
  String? selectedCatalogAlbumId;

  bool discordRpcEnabled = false;
  String discordClientId = '1324567890123456789';
  bool minimizeToTray = false;
  bool launchAtStartup = false;
  String? lastBackupFilePath;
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
      minimizeToTray = saved.minimizeToTray;
      if (!kIsWeb && Platform.isWindows) {
        unawaited(Win32Bridge.setMinimizeToTray(minimizeToTray));
      }
      launchAtStartup = saved.launchAtStartup;
      profileAvatarPreset = saved.profileAvatarPreset.clamp(0, 5);
      profileAvatarPath = saved.profileAvatarPath.trim().isEmpty
          ? null
          : saved.profileAvatarPath.trim();
      profileBannerPath = saved.profileBannerPath.trim().isEmpty
          ? null
          : saved.profileBannerPath.trim();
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

  String? _persistProfileMediaFile(String? path, String prefix) {
    if (path == null) return null;
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final source = File(trimmed);
    if (!source.existsSync()) return trimmed;
    try {
      final base = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
      final dir = Directory(
        '$base${Platform.pathSeparator}snutify${Platform.pathSeparator}profile',
      );
      if (!dir.existsSync()) dir.createSync(recursive: true);
      if (source.parent.path == dir.path) return trimmed;
      final dot = trimmed.lastIndexOf('.');
      final ext = dot >= 0 ? trimmed.substring(dot) : '.png';
      final dest = File(
        '${dir.path}${Platform.pathSeparator}${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      source.copySync(dest.path);
      return dest.path;
    } catch (_) {
      return trimmed;
    }
  }

  void setProfileAvatarPreset(int index) {
    final next = index.clamp(0, 5);
    if (profileAvatarPreset == next && profileAvatarPath == null) return;
    profileAvatarPreset = next;
    profileAvatarPath = null;
    _persistSettings();
    notifyListeners();
  }

  void setProfileAvatarPath(String? path) {
    final next = _persistProfileMediaFile(path, 'avatar');
    if (profileAvatarPath == next) return;
    profileAvatarPath = next;
    notifyListeners();
    _persistSettings();
    if (next != null &&
        !next.startsWith('http://') &&
        !next.startsWith('https://') &&
        rustReady &&
        authSession.authenticated) {
      final scope = authSession.userId.isNotEmpty ? authSession.userId : 'me';
      unawaited(
        uploadImageToR2(folder: 'avatars', scope: scope, filePath: next).then((
          url,
        ) {
          if (url != null && profileAvatarPath == next) {
            profileAvatarPath = url;
            _persistSettings();
            notifyListeners();
          }
        }),
      );
    }
  }

  void setProfileBannerPath(String? path) {
    final next = _persistProfileMediaFile(path, 'banner');
    if (profileBannerPath == next) return;
    profileBannerPath = next;
    notifyListeners();
    _persistSettings();
    if (next != null &&
        !next.startsWith('http://') &&
        !next.startsWith('https://') &&
        rustReady &&
        authSession.authenticated) {
      final scope = authSession.userId.isNotEmpty ? authSession.userId : 'me';
      unawaited(
        uploadImageToR2(folder: 'banners', scope: scope, filePath: next).then((
          url,
        ) {
          if (url != null && profileBannerPath == next) {
            profileBannerPath = url;
            _persistSettings();
            notifyListeners();
          }
        }),
      );
    }
  }

  Future<String?> uploadImageToR2({
    required String folder,
    required String scope,
    required String filePath,
  }) async {
    if (!rustReady) return null;
    try {
      final res = await rust.r2UploadImage(
        folder: folder,
        scope: scope,
        filePath: filePath,
      );
      statusNotice = 'Đã tải ảnh lên Cloudflare R2.';
      notifyListeners();
      return res.url;
    } catch (e) {
      statusNotice = 'Chưa tải được lên R2 (dùng file cục bộ): $e';
      notifyListeners();
      return null;
    }
  }

  Future<String?> uploadFileToR2({
    required String scope,
    required String filePath,
  }) async {
    if (!rustReady) return null;
    try {
      final res = await rust.r2UploadFile(scope: scope, filePath: filePath);
      statusNotice = 'Đã tải tệp lên Cloudflare R2.';
      notifyListeners();
      return res.url;
    } catch (e) {
      statusNotice = 'Chưa tải được tệp lên R2: $e';
      notifyListeners();
      return null;
    }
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
    final nextHidden = !open;
    if (playerBarOpen == open && playerBarHidden == nextHidden) return;
    playerBarOpen = open;
    playerBarHidden = nextHidden;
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

  void recordSearchHistory(String query) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final lower = clean.toLowerCase();
    searchHistory = [
      clean,
      ...searchHistory.where((q) => q.toLowerCase() != lower),
    ].take(12).toList();
  }

  void removeSearchHistoryItem(String query) {
    final lower = query.trim().toLowerCase();
    searchHistory = searchHistory
        .where((q) => q.toLowerCase() != lower)
        .toList();
    notifyListeners();
  }

  void clearSearchHistory() {
    if (searchHistory.isEmpty) return;
    searchHistory = [];
    notifyListeners();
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
    recordSearchHistory(clean);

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

  Future<bool> _tryActivateYouTubeLiveFallback(
    TrackItem resolvedTrack,
    List<TrackItem> resolvedQueue,
    int startIdx,
  ) async {
    if (resolvedTrack.source != TrackSource.youTube) return false;
    final vid =
        YoutubeVideoResolver.extractVideoId(resolvedTrack.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(resolvedTrack.id);
    if (vid == null) return false;

    YoutubeVideoStreams? streams;
    try {
      streams = await YoutubeVideoResolver.resolveVideoStreams(vid)
          .timeout(const Duration(seconds: 7));
    } catch (_) {}

    final isZeroDuration = resolvedTrack.durationSecs == BigInt.zero;
    final hasHls = streams?.hlsUrl != null && streams!.hlsUrl!.isNotEmpty;
    if (!hasHls && !isZeroDuration) return false;

    if (rustReady) {
      try {
        await rust.audioStop();
      } catch (_) {}
    }

    isLiveStream = true;
    statusNotice = null;
    playerBarOpen = true;
    playerBarHidden = false;
    karaokeOpen = false;
    miniTheatreOpen = true;
    queue = resolvedQueue;
    snapshot = _copySnapshot(
      isPlaying: true,
      hasTrack: true,
      trackId: resolvedTrack.id,
      title: resolvedTrack.title,
      artist: resolvedTrack.artist,
      source: 'youtube',
      path: resolvedTrack.pathOrUrl,
      coverArt: resolvedTrack.coverArt,
      durationSec: BigInt.zero,
      positionSec: 0,
      queueLen: resolvedQueue.length,
      queueIndex: startIdx,
      clearLastError: true,
    );
    _lastPolledTrackId = resolvedTrack.id;
    _lastPolledQueueIndex = startIdx;
    history = [
      resolvedTrack,
      ...history.where((t) => t.id != resolvedTrack.id),
    ].take(80).toList();
    if (rustReady) {
      try {
        await rust.libraryRecordHistory(track: resolvedTrack);
        await loadLibrary();
      } catch (_) {}
    }
    _syncPollingTimer();
    _persistSettings();
    notifyListeners();
    return true;
  }

  Future<void> playTrack(TrackItem track, {List<TrackItem>? queue}) async {
    isLiveStream = false;
    final playQueue = (queue != null && queue.isNotEmpty) ? queue : [track];
    final idx = playQueue.indexWhere((t) => t.id == track.id);
    final startIdx = idx < 0 ? 0 : idx;
    var resolvedQueue = List<TrackItem>.from(playQueue);
    var resolvedTrack = track;

    if (rustReady && track.pathOrUrl.startsWith('mock_')) {
      final filter = switch (track.source) {
        TrackSource.youTube => 'youtube',
        TrackSource.soundCloud => 'soundcloud',
        TrackSource.audius => 'audius',
        _ => 'all',
      };
      try {
        final found = await rust.searchTracks(
          query: '${track.title} ${track.artist}'.trim(),
          sourceFilter: filter,
        );
        if (found.isNotEmpty) {
          resolvedTrack = searchResultToTrackItem(found.first);
          resolvedQueue[startIdx] = resolvedTrack;
        }
      } catch (_) {}
    }

    if (!rustReady) {
      this.queue = resolvedQueue;
      playerBarOpen = true;
      playerBarHidden = false;
      snapshot = _copySnapshot(
        isPlaying: true,
        hasTrack: true,
        trackId: resolvedTrack.id,
        title: resolvedTrack.title,
        artist: resolvedTrack.artist,
        source: resolvedTrack.source.name.toLowerCase(),
        path: resolvedTrack.pathOrUrl,
        coverArt: resolvedTrack.coverArt,
        durationSec: resolvedTrack.durationSecs,
        positionSec: 0,
        queueLen: resolvedQueue.length,
        queueIndex: startIdx,
      );
      _lastPolledTrackId = resolvedTrack.id;
      _lastPolledQueueIndex = startIdx;
      history = [
        resolvedTrack,
        ...history.where((t) => t.id != resolvedTrack.id),
      ].take(80).toList();
      notifyListeners();
      return;
    }

    if (resolvedTrack.source == TrackSource.youTube &&
        resolvedTrack.durationSecs == BigInt.zero) {
      final activated = await _tryActivateYouTubeLiveFallback(
        resolvedTrack,
        resolvedQueue,
        startIdx,
      );
      if (activated) return;
    }

    this.queue = resolvedQueue;
    playerBarOpen = true;
    playerBarHidden = false;
    snapshot = _copySnapshot(
      isPlaying: false,
      isLoading: true,
      hasTrack: true,
      trackId: resolvedTrack.id,
      title: resolvedTrack.title,
      artist: resolvedTrack.artist,
      source: resolvedTrack.source.name.toLowerCase(),
      path: resolvedTrack.pathOrUrl,
      coverArt: resolvedTrack.coverArt,
      durationSec: resolvedTrack.durationSecs,
      positionSec: 0,
      queueLen: resolvedQueue.length,
      queueIndex: startIdx,
      clearLastError: true,
    );
    _lastPolledTrackId = resolvedTrack.id;
    _lastPolledQueueIndex = startIdx;
    history = [
      resolvedTrack,
      ...history.where((t) => t.id != resolvedTrack.id),
    ].take(80).toList();
    statusNotice = 'Đang tải luồng "${resolvedTrack.title}"...';
    notifyListeners();
    try {
      snapshot = await rust.audioSetQueueAndPlay(
        tracks: resolvedQueue,
        startIndex: startIdx,
      );
      queue = await rust.audioGetQueue();
      _lastPolledTrackId = snapshot.trackId;
      _lastPolledQueueIndex = snapshot.queueIndex;
      final snapErr = snapshot.lastError?.trim() ?? '';
      final errLower = snapErr.toLowerCase();
      final maybeLiveFailure =
          resolvedTrack.source == TrackSource.youTube &&
          snapErr.isNotEmpty &&
          (errLower.contains('quá ngắn') ||
              errLower.contains('live') ||
              errLower.contains('không tìm thấy') ||
              errLower.contains('stream') ||
              errLower.contains('http'));
      if (maybeLiveFailure &&
          await _tryActivateYouTubeLiveFallback(
            resolvedTrack,
            resolvedQueue,
            startIdx,
          )) {
        return;
      }
      statusNotice = snapErr.isNotEmpty ? snapErr : null;
      await loadLibrary();
      await _syncDiscordRpc();
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final maybeLiveFailure =
          resolvedTrack.source == TrackSource.youTube &&
          (errStr.contains('quá ngắn') ||
              errStr.contains('live') ||
              errStr.contains('không tìm thấy') ||
              errStr.contains('stream') ||
              errStr.contains('http'));
      if (maybeLiveFailure &&
          await _tryActivateYouTubeLiveFallback(
            resolvedTrack,
            resolvedQueue,
            startIdx,
          )) {
        return;
      }
      statusNotice = 'Không thể phát "${track.title}": $e';
      snapshot = _copySnapshot(
        isPlaying: false,
        isLoading: false,
        lastError: e.toString(),
      );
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

  void seekRelative(int deltaSec) {
    final dur = snapshot.durationSec.toInt();
    if (!snapshot.hasTrack || dur <= 0) return;
    final next = (snapshot.positionSec + deltaSec).round().clamp(0, dur);
    seekTo(next);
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
    if (isLiveStream && snapshot.hasTrack) {
      snapshot = _copySnapshot(isPlaying: !snapshot.isPlaying);
      _syncPollingTimer();
      _persistSettings();
      notifyListeners();
      return;
    }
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
    isLiveStream = false;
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

  Future<void> enqueueTrack(TrackItem track) async {
    if (queue.any((t) => t.id == track.id)) {
      statusNotice = 'Bài hát đã có trong danh sách.';
      notifyListeners();
      return;
    }
    var appended = false;
    if (rustReady) {
      try {
        snapshot = await rust.audioAppendToQueue(track: track);
        queue = await rust.audioGetQueue();
        appended = queue.any((t) => t.id == track.id);
      } catch (e) {
        statusNotice = 'Lỗi thêm vào hàng đợi: $e';
      }
    }
    if (!appended) {
      queue = [...queue, track];
      snapshot = _copySnapshot(queueLen: queue.length);
    }
    statusNotice = 'Đã thêm "${track.title}" vào cuối danh sách.';
    notifyListeners();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= queue.length) return;
    final target = newIndex.clamp(0, queue.length - 1);
    if (target == oldIndex) return;
    var moved = false;
    if (rustReady) {
      try {
        snapshot = await rust.audioMoveQueueItem(
          fromIndex: oldIndex,
          toIndex: target,
        );
        queue = await rust.audioGetQueue();
        moved = true;
      } catch (e) {
        statusNotice = 'Lỗi sắp xếp hàng đợi: $e';
      }
    }
    if (!moved) {
      final updated = List<TrackItem>.from(queue);
      final item = updated.removeAt(oldIndex);
      updated.insert(target, item);
      queue = updated;
      final activeIndex = updated.indexWhere((t) => t.id == snapshot.trackId);
      snapshot = _copySnapshot(
        queueLen: updated.length,
        queueIndex: activeIndex < 0 ? snapshot.queueIndex : activeIndex,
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

  Future<String?> downloadTrackMp4(
    TrackItem track, {
    int maxHeight = 720,
  }) async {
    final vid =
        YoutubeVideoResolver.extractVideoId(track.id) ??
        YoutubeVideoResolver.extractVideoId(track.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(track.coverArt ?? '');
    if (vid == null) {
      statusNotice = 'Chỉ hỗ trợ tải video MP4 cho nguồn YouTube.';
      notifyListeners();
      return null;
    }
    if (!rustReady) {
      statusNotice =
          'Đã mô phỏng tải video MP4 ${maxHeight}p "${track.title}".';
      notifyListeners();
      return 'mock_${vid}_${maxHeight}p.mp4';
    }

    statusNotice = 'Đang lấy luồng MP4 ${maxHeight}p "${track.title}"...';
    notifyListeners();
    final url = await YoutubeVideoResolver.resolveMp4DownloadUrl(
      vid,
      maxHeight: maxHeight,
    );
    if (url == null || url.isEmpty) {
      statusNotice =
          'Không tìm thấy luồng MP4 ${maxHeight}p cho "${track.title}".';
      notifyListeners();
      return null;
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final home = Platform.environment['USERPROFILE'] ?? '.';
      final destDirPath = localFolderPath.trim().isNotEmpty
          ? localFolderPath.trim()
          : '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}Spytify';
      final destDir = Directory(destDirPath);
      if (!await destDir.exists()) {
        await destDir.create(recursive: true);
      }

      final safeTitle = track.title
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final baseName = safeTitle.isEmpty ? vid : safeTitle;
      final outPath =
          '$destDirPath${Platform.pathSeparator}${baseName}_${maxHeight}p.mp4';

      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', YoutubeVideoResolver.userAgent);
      req.headers.set('Origin', 'https://www.youtube.com');
      req.headers.set('Referer', 'https://www.youtube.com/');
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        statusNotice = 'Tải MP4 thất bại (HTTP ${resp.statusCode}).';
        notifyListeners();
        return null;
      }

      final sink = File(outPath).openWrite();
      await resp.forEach(sink.add);
      await sink.flush();
      await sink.close();

      statusNotice = 'Đã tải MP4 ${maxHeight}p: $outPath';
      notifyListeners();
      return outPath;
    } catch (e) {
      statusNotice = 'Tải MP4 thất bại: $e';
      notifyListeners();
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> checkForUpdate({bool forceRepair = false}) async {
    updateChecking = true;
    notifyListeners();
    if (!rustReady) {
      updateInfo = ReleaseInfoDto(
        tagName: 'v1.5.8',
        latestVersion: '1.5.8',
        currentVersion: coreInfo?.version ?? kSpytifyFerrumVersion,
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
      unawaited(loadSpyJam());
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
      if (authSession.authenticated) {
        unawaited(loadSpyJam());
      }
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
    activeServerId = null;
    activeChannelId = null;
    spyChannels = [];
    spyMessages = [];
    statusNotice = 'Đã đăng xuất.';
    notifyListeners();
    if (rustReady) {
      unawaited(loadSpyJam());
    }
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
    await syncLibraryCloud();
  }

  Future<bool> signInWithGoogle() async {
    if (googleAuthPending) return false;
    googleAuthPending = true;
    authLoading = true;
    statusNotice = 'Đang mở trình duyệt để đăng nhập Google OAuth...';
    notifyListeners();
    if (!rustReady) {
      authSession = const AuthSessionDto(
        userId: 'google_preview_user',
        email: 'google@spytify.stream',
        displayName: 'Google Listener',
        authenticated: true,
      );
      googleAuthPending = false;
      authLoading = false;
      statusNotice = 'Đăng nhập Google thành công (Preview).';
      notifyListeners();
      return true;
    }
    try {
      authSession = await rust.authSignInGoogle();
      googleAuthPending = false;
      authLoading = false;
      statusNotice =
          'Đăng nhập Google thành công (${authSession.displayName}).';
      notifyListeners();
      unawaited(syncLibraryCloud());
      unawaited(loadSpyJam());
      return authSession.authenticated;
    } catch (e) {
      googleAuthPending = false;
      authLoading = false;
      statusNotice = 'Đăng nhập Google thất bại: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> sendOtpEmail(String email, {bool createUser = false}) async {
    if (!rustReady) return true;
    try {
      await rust.authSendOtp(email: email.trim(), createUser: createUser);
      statusNotice = 'Đã gửi mã OTP qua email tới ${email.trim()}.';
      notifyListeners();
      return true;
    } catch (e) {
      statusNotice = 'Lỗi gửi OTP: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> syncLibraryCloud() async {
    if (!rustReady) {
      statusNotice = 'Đã đồng bộ ${favorites.length} bài yêu thích (Preview).';
      notifyListeners();
      return true;
    }
    try {
      final res = await rust.librarySyncCloud();
      await loadLibrary();
      await loadAlbums();
      statusNotice =
          'Đồng bộ Cloud xong: đẩy ${res.pushedFavorites} yêu thích / ${res.pushedAlbums} album, nhận ${res.pulledFavorites} yêu thích mới.';
      notifyListeners();
      return true;
    } catch (e) {
      try {
        final count = await rust.authSyncFavorites();
        statusNotice = 'Đã đồng bộ $count bài yêu thích lên Spytify Cloud.';
        notifyListeners();
        return true;
      } catch (_) {
        statusNotice = 'Lỗi đồng bộ Cloud: $e';
        notifyListeners();
        return false;
      }
    }
  }

  Future<String?> submitSupportTicket({
    required String email,
    required String category,
    required String title,
    required String description,
  }) async {
    if (!rustReady) {
      statusNotice = 'Đã ghi nhận ticket hỗ trợ (Preview).';
      notifyListeners();
      return 'TKT-PREVIEW';
    }
    try {
      final ticketId = await rust.supportSubmitTicket(
        email: email,
        category: category,
        title: title,
        description: description,
      );
      statusNotice = 'Đã gửi Ticket hỗ trợ ($ticketId).';
      notifyListeners();
      return ticketId;
    } catch (e) {
      statusNotice = 'Gửi Ticket thất bại: $e';
      notifyListeners();
      return null;
    }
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
              ? SpyJamServerDto(
                  id: s.id,
                  name: cleanName,
                  iconText: cleanIcon,
                  iconUrl: s.iconUrl,
                  description: description.trim(),
                  accentColor: accent,
                )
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

  SpyJamServerDto _fallbackOfficialServer() => const SpyJamServerDto(
    id: 'srv_spytify_official',
    name: 'Cộng đồng Spytify',
    iconText: 'SP',
    description: 'Máy chủ cộng đồng chính thức của Spytify',
    accentColor: '#FF2A55',
  );

  SpyJamServerDto _fallbackLofiServer() => const SpyJamServerDto(
    id: 'srv_lofi',
    name: 'Lofi Chill Hub',
    iconText: '☕',
    description: 'Không gian thư thái, học tập, đọc sách và trò chuyện.',
    accentColor: '#FF6A88',
  );

  List<SpyJamChannelDto> _fallbackChannels(String serverId) {
    if (serverId == 'srv_spytify_official') {
      return const [
        SpyJamChannelDto(
          id: 'ch_official_welcome',
          serverId: 'srv_spytify_official',
          name: 'chào-mừng',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_general',
          serverId: 'srv_spytify_official',
          name: 'chung',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_music',
          serverId: 'srv_spytify_official',
          name: 'chia-sẻ-nhạc',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_voice',
          serverId: 'srv_spytify_official',
          name: 'Phòng nghe nhạc',
          kind: 'voice',
        ),
      ];
    }
    if (serverId == 'srv_lofi') {
      return const [
        SpyJamChannelDto(
          id: 'srv_lofi_chill_chat',
          serverId: 'srv_lofi',
          name: 'chill-chat',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_nhac_hay',
          serverId: 'srv_lofi',
          name: 'nhạc-hay',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_study',
          serverId: 'srv_lofi',
          name: 'Phòng Học Tập & Chill',
          kind: 'voice',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_lounge',
          serverId: 'srv_lofi',
          name: 'Lounge',
          kind: 'voice',
        ),
      ];
    }
    return const [];
  }

  List<SpyJamMessageDto> _fallbackMessages(String channelId) {
    if (channelId == 'ch_official_welcome' ||
        channelId.endsWith('_chao_mung')) {
      return [
        SpyJamMessageDto(
          id: 'local_welcome',
          channelId: channelId,
          senderName: 'Spytify Administration',
          body:
              'Chào mừng bạn đến với Cộng đồng Spytify!\n\n'
              'Cảm ơn bạn thật nhiều vì đã tải xuống, tin tưởng và sử dụng Spytify để nghe nhạc mỗi ngày ❤️\n'
              'Mỗi lượt cài đặt, góp ý sửa lỗi hay chia sẻ một bài hát từ bạn đều là động lực rất lớn giúp mình tiếp tục cải thiện ứng dụng tốt hơn từng bản cập nhật.\n\n'
              'Tại đây bạn có thể:\n'
              '• Ghé #chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới\n'
              '• Ghé #chia-sẻ-nhạc để giới thiệu bài hát/album tâm đắc\n'
              '• Vào Phòng Nghe Nhạc nếu muốn nghe nhạc chung theo thời gian thực\n\n'
              '— Thank you so much for using Spytify! Enjoy your music. —',
          reactions: const ['❤️ 2'],
          sharedAlbumCount: 0,
          createdAt: '12:46 PM',
        ),
      ];
    }
    if (channelId == 'srv_lofi_chill_chat') {
      return [
        SpyJamMessageDto(
          id: 'lofi_m1',
          channelId: channelId,
          senderName: 'Minh Anh',
          body: 'Chào cả nhà, hôm nay mọi người đang nghe gì vậy?',
          reactions: const ['❤️ 2'],
          sharedAlbumCount: 0,
          createdAt: '10:00 AM',
        ),
        SpyJamMessageDto(
          id: 'lofi_m2',
          channelId: channelId,
          senderName: 'Mai Linh',
          body: 'Mình đang cày lại album mới, chill lắm luôn ☕',
          reactions: const [],
          sharedAlbumCount: 0,
          createdAt: '10:03 AM',
        ),
        SpyJamMessageDto(
          id: 'lofi_m3',
          channelId: channelId,
          senderName: 'Tuấn',
          body: 'Cho mình xin vài playlist lofi để code buổi tối với!',
          replyPreview:
              'Mai Linh: Mình đang cày lại album mới, chill lắm luôn ☕',
          reactions: const ['🔥 2'],
          sharedAlbumCount: 0,
          createdAt: '10:06 AM',
        ),
      ];
    }
    if (channelId == 'ch_official_general') {
      return [
        SpyJamMessageDto(
          id: 'official_general_1',
          channelId: channelId,
          senderName: 'Mai Linh',
          body: 'Chào mọi người! Hôm nay mọi người đang nghe album gì vậy?',
          reactions: const [],
          sharedAlbumCount: 0,
          createdAt: '12:50 PM',
        ),
      ];
    }
    if (channelId == 'srv_lofi_nhac_hay' || channelId == 'ch_official_music') {
      return [
        SpyJamMessageDto(
          id: 'local_share_1',
          channelId: channelId,
          senderName: 'Spytify Administration',
          body: 'Chia sẻ album tâm đắc của bạn cho cộng đồng nhé 🎧',
          reactions: const ['❤️ 2'],
          sharedAlbumTitle: 'Mộng Mơ',
          sharedAlbumCount: 4,
          createdAt: '12:55 PM',
        ),
      ];
    }
    return const [];
  }

  Future<void> loadSpyJam() async {
    if (!rustReady) {
      if (spyServers.isEmpty) {
        activeServerId = null;
        activeChannelId = null;
        spyChannels = [];
        spyMessages = [];
        notifyListeners();
        return;
      }
      activeServerId ??= spyServers.first.id;
      if (spyChannels.isEmpty || spyChannels.first.serverId != activeServerId) {
        final serverId = activeServerId!;
        spyMessages = [];
        spyChannels = [
          SpyJamChannelDto(
            id: '${serverId}_general',
            serverId: serverId,
            name: 'trò-chuyện-chung',
            kind: 'text',
          ),
          SpyJamChannelDto(
            id: '${serverId}_voice',
            serverId: serverId,
            name: 'Phòng thoại chung',
            kind: 'voice',
          ),
        ];
      }
      if (activeChannelId == null ||
          !spyChannels.any((ch) => ch.id == activeChannelId)) {
        activeChannelId = spyChannels.first.id;
      }
      notifyListeners();
      return;
    }
    try {
      var fetched = await rust.spyjamFetchServers();
      if (fetched.isEmpty) {
        fetched = [_fallbackOfficialServer(), _fallbackLofiServer()];
      } else if (!fetched.any((s) => s.id != 'srv_spytify_official')) {
        fetched = [...fetched, _fallbackLofiServer()];
      }
      spyServers = fetched;
      for (final srv in spyServers) {
        if (srv.description != null && srv.description!.trim().isNotEmpty) {
          spyServerDescriptions.putIfAbsent(
            srv.id,
            () => srv.description!.trim(),
          );
        }
        if (srv.accentColor != null && srv.accentColor!.trim().isNotEmpty) {
          spyServerAccents.putIfAbsent(srv.id, () => srv.accentColor!.trim());
        }
      }
      if (spyServers.isEmpty) {
        activeServerId = null;
        activeChannelId = null;
        spyChannels = [];
        spyMessages = [];
      } else {
        if (activeServerId == null ||
            !spyServers.any((s) => s.id == activeServerId)) {
          activeServerId = spyServers.first.id;
        }
        notifyListeners();
        await selectServer(activeServerId!);
      }
    } catch (e) {
      statusNotice = 'Lỗi tải SpyJam: $e';
      spyServers = [_fallbackOfficialServer(), _fallbackLofiServer()];
      activeServerId = spyServers.first.id;
      spyChannels = _fallbackChannels(activeServerId!);
      activeChannelId = spyChannels.isEmpty ? null : spyChannels.first.id;
      spyMessages = activeChannelId == null
          ? const []
          : _fallbackMessages(activeChannelId!);
    }
    notifyListeners();
  }

  Future<void> selectServer(String serverId) async {
    activeServerId = serverId;
    if (!rustReady) {
      await loadSpyJam();
      return;
    }
    var fetchedChannels = await rust.spyjamFetchChannels(serverId: serverId);
    if (fetchedChannels.isEmpty) {
      fetchedChannels = _fallbackChannels(serverId);
    }
    spyChannels = fetchedChannels;
    if (spyChannels.isNotEmpty) {
      await selectChannel(spyChannels.first.id);
    } else {
      activeChannelId = null;
      spyMessages = [];
    }
    notifyListeners();
  }

  void createSpyJamChannel({required String name, required String kind}) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final serverId = activeServerId ?? 'srv_lofi';
    final channelId =
        '${serverId}_${kind}_${DateTime.now().millisecondsSinceEpoch}';
    final created = SpyJamChannelDto(
      id: channelId,
      serverId: serverId,
      name: clean,
      kind: kind,
    );
    spyChannels = [...spyChannels, created];
    if (kind == 'voice') {
      toggleVoiceCall(roomName: clean);
    } else {
      activeChannelId = channelId;
      spyMessages = [];
    }
    statusNotice = kind == 'voice'
        ? 'Đã tạo phòng thoại "$clean".'
        : 'Đã tạo kênh #$clean.';
    notifyListeners();
  }

  Future<bool> joinSpyJamByInvite(String rawLink) async {
    final trimmed = rawLink.trim();
    if (trimmed.isEmpty) return false;
    final slug = trimmed
        .replaceFirst(RegExp(r'^spytify://station/join/'), '')
        .replaceAll('/', '')
        .trim();
    if (slug.isEmpty) return false;

    for (final s in spyServers) {
      if (s.id.toLowerCase() == slug.toLowerCase() ||
          s.name.toLowerCase() == slug.toLowerCase()) {
        await selectServer(s.id);
        return true;
      }
    }

    final pretty = slug.startsWith('srv_')
        ? slug.substring(4).replaceAll('_', ' ').trim()
        : slug;
    final serverName = pretty.isEmpty ? 'Trạm Spy Jam' : pretty;
    final id = 'srv_join_${DateTime.now().millisecondsSinceEpoch}';
    spyServers = [
      ...spyServers,
      SpyJamServerDto(id: id, name: serverName, iconText: '🎧'),
    ];
    activeServerId = id;
    spyChannels = [
      SpyJamChannelDto(
        id: '${id}_general',
        serverId: id,
        name: 'trò-chuyện-chung',
        kind: 'text',
      ),
      SpyJamChannelDto(
        id: '${id}_voice',
        serverId: id,
        name: 'Phòng thoại chung',
        kind: 'voice',
      ),
    ];
    activeChannelId = spyChannels.first.id;
    spyMessages = [];
    statusNotice = 'Đã tham gia máy chủ "$serverName".';
    notifyListeners();
    return true;
  }

  Future<void> selectChannel(String channelId) async {
    activeChannelId = channelId;
    if (rustReady) {
      var fetched = await rust.spyjamFetchMessages(channelId: channelId);
      if (fetched.isEmpty) {
        fetched = _fallbackMessages(channelId);
      }
      spyMessages = fetched;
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
      livekitServerUrl = null;
      livekitRoomToken = null;
      livekitStatus = '';
    } else {
      inVoiceCall = true;
      voiceRoomName = roomName;
      livekitStatus = rustReady ? 'Đang lấy token LiveKit...' : 'Preview';
      if (rustReady) {
        final rawRoom =
            'spytify_srv_${activeServerId ?? 'custom'}_${activeChannelId ?? roomName}';
        final participant = authSession.displayName.isNotEmpty
            ? authSession.displayName
            : 'Spytify Listener';
        unawaited(
          rust
              .livekitFetchRoomToken(
                roomName: rawRoom,
                serverId: activeServerId,
                participantName: participant,
              )
              .then((info) {
                if (!inVoiceCall) return;
                livekitServerUrl = info.serverUrl;
                livekitRoomToken = info.token;
                livekitStatus =
                    'Đã cấp LiveKit JWT (${info.source}) · ${info.serverUrl}';
                notifyListeners();
              })
              .catchError((Object e) {
                if (!inVoiceCall) return;
                livekitStatus = 'Chưa nối LiveKit SFU: $e';
                notifyListeners();
              }),
        );
      }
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

  void openKaraokeOverlay() {
    miniTheatreOpen = false;
    karaokeOpen = true;
    loadLyricsForCurrentTrack();
    notifyListeners();
  }

  void closeKaraokeOverlay() {
    if (!karaokeOpen) return;
    karaokeOpen = false;
    notifyListeners();
  }

  void toggleKaraokeOverlay() {
    if (karaokeOpen) {
      closeKaraokeOverlay();
    } else {
      openKaraokeOverlay();
    }
  }

  void openMiniTheatre() {
    karaokeOpen = false;
    miniTheatreOpen = true;
    loadLyricsForCurrentTrack();
    notifyListeners();
  }

  void closeMiniTheatre() {
    if (!miniTheatreOpen) return;
    miniTheatreOpen = false;
    notifyListeners();
  }

  void toggleMiniTheatre() {
    if (miniTheatreOpen) {
      closeMiniTheatre();
    } else {
      openMiniTheatre();
    }
  }

  void setMiniTheatreSize(MiniTheatreSize size) {
    if (miniTheatreSize == size) return;
    miniTheatreSize = size;
    notifyListeners();
  }

  void cycleMiniTheatreSize() {
    const vals = MiniTheatreSize.values;
    final idx = vals.indexOf(miniTheatreSize);
    miniTheatreSize = vals[(idx + 1) % vals.length];
    notifyListeners();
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
      catalogOverview = const CatalogOverviewDto(
        artistsCount: 0,
        albums: [],
        tracks: [],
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
              minimizeToTray: minimizeToTray,
              launchAtStartup: launchAtStartup,
              profileAvatarPath: profileAvatarPath ?? '',
              profileBannerPath: profileBannerPath ?? '',
              profileAvatarPreset: profileAvatarPreset,
            ),
          )
          .catchError((_) {}),
    );
  }

  void setMinimizeToTray(bool enabled) {
    if (minimizeToTray == enabled) return;
    minimizeToTray = enabled;
    if (!kIsWeb && Platform.isWindows) {
      unawaited(Win32Bridge.setMinimizeToTray(enabled));
    }
    _persistSettings();
    statusNotice = enabled
        ? 'Đã bật chạy nền khi đóng cửa sổ.'
        : 'Đã tắt chế độ chạy nền.';
    notifyListeners();
  }

  Future<void> setLaunchAtStartup(bool enabled) async {
    if (launchAtStartup == enabled) return;
    launchAtStartup = enabled;
    _persistSettings();
    if (!kIsWeb && Platform.isWindows && rustReady) {
      try {
        if (enabled) {
          await Process.run('reg', [
            'add',
            r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
            '/v',
            'SpytifyFerrum',
            '/t',
            'REG_SZ',
            '/d',
            '"${Platform.resolvedExecutable}"',
            '/f',
          ]);
        } else {
          await Process.run('reg', [
            'delete',
            r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
            '/v',
            'SpytifyFerrum',
            '/f',
          ]);
        }
      } catch (_) {}
    }
    statusNotice = enabled
        ? 'Đã bật tự khởi động cùng Windows.'
        : 'Đã tắt tự khởi động cùng Windows.';
    notifyListeners();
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
        isLiveStream ||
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
    bool? isLoading,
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
    String? lastError,
    bool clearLastError = false,
  }) {
    return PlaybackSnapshot(
      isPlaying: isPlaying ?? snapshot.isPlaying,
      isLoading: isLoading ?? snapshot.isLoading,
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
      lastError: clearLastError ? null : (lastError ?? snapshot.lastError),
    );
  }

  String _portableUrlForTrack(TrackItem t) {
    final p = t.pathOrUrl.trim();
    if (p.startsWith('http://') || p.startsWith('https://')) return p;
    if (t.source == TrackSource.youTube) {
      final vid =
          YoutubeVideoResolver.extractVideoId(p) ??
          YoutubeVideoResolver.extractVideoId(t.id) ??
          YoutubeVideoResolver.extractVideoId(t.coverArt ?? '');
      if (vid != null) {
        return 'https://www.youtube.com/watch?v=$vid';
      }
    }
    return p;
  }

  Map<String, dynamic> _serializePortableTrack(TrackItem t) {
    return {
      'id': t.id,
      'title': t.title,
      'artist': t.artist,
      'album': t.album,
      'durationSecs': t.durationSecs.toInt(),
      'source': t.source.name,
      'url': _portableUrlForTrack(t),
      'pathOrUrl': t.pathOrUrl,
      'coverArt': t.coverArt,
    };
  }

  TrackSource _parseTrackSource(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    return switch (lower) {
      'local' => TrackSource.local,
      'audius' => TrackSource.audius,
      'soundcloud' => TrackSource.soundCloud,
      'catalog' => TrackSource.catalog,
      _ => TrackSource.youTube,
    };
  }

  TrackItem? _deserializePortableTrack(Map<String, dynamic> raw) {
    final id = (raw['id'] as String? ?? '').trim();
    if (id.isEmpty) return null;
    final url = (raw['url'] as String? ?? '').trim();
    final pathOrUrl = (raw['pathOrUrl'] as String? ?? '').trim();
    final resolvedPath =
        (url.startsWith('http://') || url.startsWith('https://'))
        ? url
        : (pathOrUrl.isNotEmpty ? pathOrUrl : id);
    return TrackItem(
      id: id,
      title: (raw['title'] as String? ?? 'Unknown Track').trim(),
      artist: (raw['artist'] as String? ?? 'Unknown Artist').trim(),
      album: (raw['album'] as String? ?? '').trim(),
      durationSecs: BigInt.from((raw['durationSecs'] as num?)?.toInt() ?? 0),
      pathOrUrl: resolvedPath,
      coverArt: (raw['coverArt'] as String?)?.trim(),
      source: _parseTrackSource(raw['source'] as String?),
    );
  }

  Future<({String json, String? savedPath, int albumCount, int trackCount})>
  exportBackupJson() async {
    final exportedAlbums = <Map<String, dynamic>>[];
    var totalTracks = 0;

    for (final alb in albums) {
      final tracks = rustReady
          ? await rust.libraryAlbumGetTracks(albumId: alb.id)
          : (_mockAlbumTracks[alb.id] ?? const <TrackItem>[]);
      totalTracks += tracks.length;
      exportedAlbums.add({
        'id': alb.id,
        'name': alb.name,
        'coverArt': alb.coverArt,
        'tracks': tracks.map(_serializePortableTrack).toList(),
      });
    }

    final payload = {
      'version': kSpytifyFerrumVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': {
        'locale': locale,
        'themeMode': themeMode.name,
        'accentId': accentPreset.id,
        'crossfadeSecs': crossfadeSecs,
      },
      'favorites': favorites.map(_serializePortableTrack).toList(),
      'albums': exportedAlbums,
    };

    final prettyJson = const JsonEncoder.withIndent('  ').convert(payload);
    String? savedPath;
    if (!kIsWeb && rustReady) {
      try {
        final home = Platform.environment['USERPROFILE'];
        if (home != null && home.isNotEmpty) {
          final sep = Platform.pathSeparator;
          final dir = Directory('$home${sep}Downloads');
          if (!dir.existsSync()) dir.createSync(recursive: true);
          final ts = DateTime.now().millisecondsSinceEpoch;
          final file = File('${dir.path}${sep}spytify-ferrum-backup-$ts.json');
          await file.writeAsString(prettyJson);
          savedPath = file.path;
          lastBackupFilePath = savedPath;
        }
      } catch (_) {}
    }

    statusNotice = savedPath != null
        ? 'Đã xuất sao lưu ${exportedAlbums.length} album ($totalTracks bài) tới $savedPath'
        : 'Đã sao chép JSON sao lưu ${exportedAlbums.length} album ($totalTracks bài).';
    notifyListeners();
    return (
      json: prettyJson,
      savedPath: savedPath,
      albumCount: exportedAlbums.length,
      trackCount: totalTracks,
    );
  }

  Future<String> importBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Tệp JSON sao lưu không đúng định dạng.');
    }

    var restoredAlbums = 0;
    var restoredTracks = 0;
    var restoredFavs = 0;

    final rawAlbums = decoded['albums'];
    if (rawAlbums is List) {
      for (final entry in rawAlbums) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final name = (map['name'] as String? ?? map['title'] as String? ?? '')
            .trim();
        if (name.isEmpty) continue;

        String? targetId;
        for (final existing in albums) {
          if (existing.name.toLowerCase() == name.toLowerCase()) {
            targetId = existing.id;
            break;
          }
        }
        if (targetId == null) {
          await createAlbum(name);
          targetId = selectedAlbumId;
          if (targetId != null) restoredAlbums++;
        }
        if (targetId == null) continue;

        final rawTracks = map['tracks'];
        if (rawTracks is List) {
          for (final tRaw in rawTracks) {
            if (tRaw is! Map) continue;
            final track = _deserializePortableTrack(
              Map<String, dynamic>.from(tRaw),
            );
            if (track != null) {
              await addTrackToAlbum(targetId, track);
              restoredTracks++;
            }
          }
        }
      }
    }

    final rawFavs = decoded['favorites'];
    if (rawFavs is List) {
      for (final fRaw in rawFavs) {
        if (fRaw is! Map) continue;
        final track = _deserializePortableTrack(
          Map<String, dynamic>.from(fRaw),
        );
        if (track != null && !favoriteIds.contains(track.id)) {
          await toggleFavorite(track);
          restoredFavs++;
        }
      }
    }

    await loadLibrary();
    await loadAlbums();
    final msg =
        'Đã khôi phục $restoredAlbums album ($restoredTracks bài hát kèm URL) và $restoredFavs bài yêu thích.';
    statusNotice = msg;
    notifyListeners();
    return msg;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _sleepTimer?.cancel();
    super.dispose();
  }
}
