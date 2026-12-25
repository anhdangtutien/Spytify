import { describe, expect, it, vi } from 'vitest';
import { getTranslation, LanguageCode } from '../locales/i18n';
import {
  buildWeeklyMixAlbums,
  buildDailyMixAlbums,
  getIsoWeekInfo,
  getLocalDayInfo,
  getUserWeeklyMixWeekNumber,
  isMusicOnlyMixItem,
} from './weeklyMix';
import { BROWSE_CATEGORIES, getBrowseCategoryLabel } from './browseCategories';
import { getPlatformQuickTags, OnlinePlatformKey } from './platformQuickTags';
import { getOrResolveArtistAvatar, isValidArtistAvatarUrl, POPULAR_ARTIST_AVATARS } from './artistAvatars';
import { buildCombinedArtistMix, filterOutPlaylistCompilations } from './artistMixBuilder';
import { SearchResult, Track } from '../types';
import homeViewSource from '../components/HomeTrendingView.tsx?raw';
import homeDataSource from '../components/home/homeData.ts?raw';
import heroCarouselSource from '../components/home/HeroCarousel.tsx?raw';
import artistShelfSource from '../components/home/ArtistShelf.tsx?raw';
import topMixShelfSource from '../components/home/TopMixShelf.tsx?raw';
import top10ShelfSource from '../components/home/Top10Shelf.tsx?raw';
import dailyWeeklyMixShelfSource from '../components/home/DailyWeeklyMixShelf.tsx?raw';
import aiMixViewSource from '../components/AiMixView.tsx?raw';
// Home markup/data was split into home/homeData.ts + home/HeroCarousel.tsx; the
// design assertions below intentionally scan the combined sources.
const homeSource = [homeViewSource, homeDataSource, heroCarouselSource, artistShelfSource, topMixShelfSource, top10ShelfSource, dailyWeeklyMixShelfSource].join('\n');
import sidebarSource from '../components/Sidebar.tsx?raw';
import libraryAlbumSource from '../components/LibraryAlbumView.tsx?raw';
import albumsViewSource from '../components/AlbumsView.tsx?raw';
import searchSource from '../components/SearchView.tsx?raw';
import artistMixModalSource from '../components/ArtistMixModal.tsx?raw';
import featureNoticeModalSource from '../components/FeatureNoticeModal.tsx?raw';
import profileViewSource from '../components/ProfileView.tsx?raw';
import communityViewSource from '../components/CommunityView.tsx?raw';
import appSource from '../App.tsx?raw';

const SAMPLE_CURATED: Record<string, SearchResult[]> = {
  usuk: Array.from({ length: 8 }, (_, i) => ({
    title: `USUK Hit ${i + 1}`,
    artist: i % 2 === 0 ? 'Joji' : 'The Weeknd',
    album: 'Hot 100',
    duration_secs: 200 + i,
    source: 'youtube',
    url_or_id: `usuk_vid_${i + 1}`,
    thumbnail: `https://i.ytimg.com/vi/usuk_vid_${i + 1}/hqdefault.jpg`,
  })),
  lofi: Array.from({ length: 8 }, (_, i) => ({
    title: `Lofi Chill ${i + 1}`,
    artist: 'Lofi Girl',
    album: 'Study Beats',
    duration_secs: 190 + i,
    source: 'youtube',
    url_or_id: `lofi_vid_${i + 1}`,
    thumbnail: `https://i.ytimg.com/vi/lofi_vid_${i + 1}/hqdefault.jpg`,
  })),
  nightdrive: Array.from({ length: 8 }, (_, i) => ({
    title: `Night Drive ${i + 1}`,
    artist: 'Kavinsky',
    album: 'Midnight Run',
    duration_secs: 210 + i,
    source: 'youtube',
    url_or_id: `night_vid_${i + 1}`,
    thumbnail: `https://i.ytimg.com/vi/night_vid_${i + 1}/hqdefault.jpg`,
  })),
};

describe('getIsoWeekInfo', () => {
  it('computes Monday-based ISO week keys consistently within the same week and advances next Monday', () => {
    const sunday = new Date(2026, 4, 10); // Sunday May 10, 2026
    const monday = new Date(2026, 4, 11); // Monday May 11, 2026
    const wednesday = new Date(2026, 4, 13);

    const sunInfo = getIsoWeekInfo(sunday);
    const monInfo = getIsoWeekInfo(monday);
    const wedInfo = getIsoWeekInfo(wednesday);

    expect(sunInfo.weekKey).toMatch(/^\d{4}-W\d{2}$/);
    expect(monInfo.weekKey).toBe(wedInfo.weekKey);
    expect(monInfo.weekKey).not.toBe(sunInfo.weekKey);
  });
});

describe('buildWeeklyMixAlbums', () => {
  it('returns 5 non-empty deterministic Weekly Mix albums (01..05) with distinct heroCover and artistsCaption', () => {
    const favorites: Track[] = [
      {
        id: 'usuk_vid_1',
        title: 'USUK Hit 1',
        artist: 'Joji',
        album: 'Hot 100',
        duration_secs: 200,
        path_or_url: 'usuk_vid_1',
        cover_art: 'https://i.ytimg.com/vi/usuk_vid_1/hqdefault.jpg',
        source: 'youtube',
      },
    ];
    const history = [
      {
        track_id: 'usuk_vid_2',
        track_title: 'USUK Hit 2',
        artist: 'The Weeknd',
        source: 'youtube',
        duration_secs: 201,
        path_or_url: 'usuk_vid_2',
      },
      {
        track_id: 'usuk_vid_2',
        track_title: 'USUK Hit 2',
        artist: 'The Weeknd',
        source: 'youtube',
        duration_secs: 201,
        path_or_url: 'usuk_vid_2',
      },
    ];

    const fixedDate = new Date(2026, 4, 13);
    const mixesA = buildWeeklyMixAlbums({
      history,
      favorites,
      recentArtists: [{ artist: 'Joji', count: 40 }],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: fixedDate,
    });
    const mixesB = buildWeeklyMixAlbums({
      history,
      favorites,
      recentArtists: [{ artist: 'Joji', count: 40 }],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: fixedDate,
    });

    expect(mixesA).toHaveLength(7);
    expect(mixesA.map((m) => m.mixNumber)).toEqual(['01', '02', '03', '04', '05', '06', '07']);
    expect(mixesA.map((m) => m.tracks.map((t) => t.url_or_id))).toEqual(
      mixesB.map((m) => m.tracks.map((t) => t.url_or_id))
    );

    const heroCovers = mixesA.map((m) => m.heroCover).filter(Boolean);
    expect(new Set(heroCovers).size).toBe(7);

    for (const mix of mixesA) {
      expect(mix.tracks.length).toBeGreaterThanOrEqual(8);
      expect(mix.track_count).toBe(mix.tracks.length);
      expect(mix.artistsCaption.length).toBeGreaterThan(0);
      expect(mix.mosaicCovers.length).toBeGreaterThan(0);
      expect(mix.mosaicCovers.length).toBeLessThanOrEqual(4);
      const ids = mix.tracks.map((t) => t.url_or_id);
      expect(new Set(ids).size).toBe(ids.length);
    }

    // Discovery (02) should exclude already-known tracks when fresh candidates >= 6
    const discovery = mixesA.find((m) => m.mixNumber === '02')!;
    const discIds = discovery.tracks.map((t) => t.url_or_id);
    expect(discIds).not.toContain('usuk_vid_1');
    expect(discIds).not.toContain('usuk_vid_2');
  });

  it('computes real-time local calendar day info and rotates Daily Mix albums (01..05) cleanly per day', () => {
    const day1 = new Date(2026, 11, 10);
    const day2 = new Date(2026, 11, 11);
    expect(getLocalDayInfo(day1).dayKey).toBe('2026-12-10');
    expect(getLocalDayInfo(day2).dayKey).toBe('2026-12-11');

    const daily1 = buildDailyMixAlbums({
      history: [],
      favorites: [],
      recentArtists: [{ artist: 'Joji', count: 10 }],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: day1,
    });
    const daily2 = buildDailyMixAlbums({
      history: [],
      favorites: [],
      recentArtists: [{ artist: 'Joji', count: 10 }],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: day2,
    });

    expect(daily1).toHaveLength(7);
    expect(daily1.map((m) => m.mixNumber)).toEqual(['01', '02', '03', '04', '05', '06', '07']);
    expect(new Set(daily1.map((m) => m.heroCover).filter(Boolean)).size).toBe(7);
    for (const mix of daily1) {
      expect(mix.tracks.length).toBeGreaterThanOrEqual(8);
      const ids = mix.tracks.map((t) => t.url_or_id);
      expect(new Set(ids).size).toBe(ids.length);
    }
    expect(daily1.map((m) => m.tracks.map((t) => t.url_or_id))).not.toEqual(
      daily2.map((m) => m.tracks.map((t) => t.url_or_id))
    );
  });
});

describe('HomeTrendingView & Sidebar layout, branding & icon redesign', () => {
  it('removes Discover More, Themed Collections, arrow scroll buttons, Top 10 Refresh/Play buttons, and YT/SC/AU badges', () => {
    expect(homeSource).not.toContain('<Sparkles');
    expect(homeSource).not.toContain('trending.discoverMore');
    expect(homeSource).not.toContain('trending.collections');
    expect(homeSource).not.toContain('THEMED_COLLECTIONS');
    expect(homeSource).not.toContain('scrollRecentArtists');
    expect(homeSource).not.toContain('Phát Top 10');
    expect(homeSource).not.toContain('aimix.refresh');

    expect(homeSource).toContain('top10ScrollRef');
    expect(homeSource).toContain('RADIO_CARD_PALETTES');
    expect(homeSource).toMatch(/>\s*SPY MIX\s*</);
    expect(homeSource).toContain('{mix.mixNumber}');
    expect(homeSource).toContain('Daily Mix');
    expect(homeSource).not.toContain('renderEditorialMixShelf(weeklyMixAlbums');
    expect(homeSource).toContain('liveDayKey');

    // Home shelves are capped at 10 cards and Your Top Artists / Your top mix share the same typography.
    expect(homeViewSource).toContain('DEFAULT_FEATURED_ARTISTS.slice(0, 10)');
    expect(homeViewSource).toContain('slice(0, 10)');
    expect(homeViewSource).toContain('return out.slice(0, 10);');
    expect(artistShelfSource).toContain('text-base sm:text-lg font-black text-white tracking-tight');
    expect(topMixShelfSource).toContain('text-base sm:text-lg font-black text-white tracking-tight');
    expect(artistShelfSource).toContain('text-[13px] sm:text-sm font-black tracking-tight leading-tight truncate');
    expect(topMixShelfSource).toContain('text-[13px] sm:text-sm font-black tracking-tight leading-tight truncate');

    // Carousels navigate with the arrow buttons only; mouse-wheel hijacking is removed.
    expect(homeViewSource).not.toContain("addEventListener('wheel'");
    expect(homeViewSource).not.toContain('bindHorizontalWheel');
    // Artist cards show the artist name only (no "Mix" suffix); Top Mix cards keep it.
    expect(artistShelfSource).not.toContain('{artistItem.artist} Mix');
    expect(topMixShelfSource).toContain('{artistItem.artist} Mix');
    // AI Mix carousels also rely on their arrow buttons instead of wheel hijacking.
    expect(aiMixViewSource).not.toContain("addEventListener('wheel'");
    expect(aiMixViewSource).toContain("scrollRecentArtists('right')");
    expect(aiMixViewSource).toContain('scrollGenres(220)');

    expect(sidebarSource).not.toContain('>YT<');
    expect(sidebarSource).not.toContain('>SC<');
    expect(sidebarSource).not.toContain('>AU<');

    expect(homeSource).toContain('<SpyJamIcon');
    expect(homeSource).toMatch(/Top Row: Brand Pill[\s\S]{0,450}<SpyJamIcon[\s\S]{0,450}SPY MIX/);
    expect(homeSource).toMatch(/Top-Left Brand Audio Badge[\s\S]{0,350}<SpyJamIcon[\s\S]{0,800}\{seriesLabel\}/);
    expect(homeSource).not.toMatch(/Top Row: Brand Pill[\s\S]{0,450}<AudioLines/);
    expect(homeSource).not.toMatch(/Top-Left Brand Audio Badge[\s\S]{0,350}<AudioLines/);
    expect(homeSource).toContain('cardPaletteHex = RADIO_CARD_PALETTES');
    expect(homeSource).toContain('Xem Mix');
  });

  it('uses Spytify Album Detail UI for youtube, soundcloud, audius, local, and favorites views', () => {
    expect(libraryAlbumSource).toContain('handleShufflePlay');
    expect(libraryAlbumSource).toContain('externalFilterQuery={filterQuery}');
    expect(libraryAlbumSource).toContain('hideSearchBar');
    expect(libraryAlbumSource).toContain('spytify-vinyl-disc');
    expect(libraryAlbumSource).toContain('overflow-visible');
    expect(libraryAlbumSource).toContain("isCoverHovered ? 'z-30' : 'z-10'");
    expect(libraryAlbumSource).toContain('rounded-t-2xl');

    expect(appSource).toContain('<LibraryAlbumView');
    expect(appSource).toContain("currentView === 'youtube'");
    expect(appSource).toContain("currentView === 'soundcloud'");
    expect(appSource).toContain("currentView === 'audius'");
    expect(appSource).toContain("currentView === 'local'");
    expect(appSource).toContain("currentView === 'favorites'");
  });

  it('provides Spotify-style Browse all colorful tilted genre cards in SearchView', () => {
    expect(BROWSE_CATEGORIES.length).toBeGreaterThanOrEqual(12);
    const ids = BROWSE_CATEGORIES.map((c) => c.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const item of BROWSE_CATEGORIES) {
      expect(item.bgHex).toMatch(/^#[0-9a-fA-F]{6}$/);
      expect(item.coverUrl).toMatch(/^https?:\/\//);
      expect(item.coverUrl).not.toContain('jfKfPfyJRdk');
      expect(item.coverUrl).not.toContain('w-sQRS-Mun8');
      expect(item.multiSourceQuery.trim().length).toBeGreaterThan(0);
      expect(getBrowseCategoryLabel(item, 'vi').length).toBeGreaterThan(0);
      expect(getBrowseCategoryLabel(item, 'en-US').length).toBeGreaterThan(0);
    }

    expect(searchSource).toContain('BROWSE_CATEGORIES');
    expect(searchSource).toContain('activeBrowseCategory');
    expect(searchSource).toContain('rotate-[24deg]');
    expect(searchSource).toContain('data-keep-dark="true"');
    expect(searchSource).toContain("onSearchOnline(category.multiSourceQuery, 'soundcloud')");
    expect(searchSource).toContain("onSearchOnline(category.multiSourceQuery, 'audius')");
    expect(searchSource).not.toContain('2xl:grid-cols-6');
    expect(searchSource).toMatch(/Local tracks matched — vertical list[\s\S]{0,600}flex flex-col space-y-1/);
    expect(searchSource.indexOf('search.onlineResults')).toBeLessThan(searchSource.indexOf('nav.localMusic'));
  });

  it('separates solo artists above Your top mix and blends tracks from all side-circle companion artists', () => {
    const rawWithCompilations: SearchResult[] = [
      { title: 'playlist-Mac Demarco♡', artist: 'music♡', album: 'Mix', duration_secs: 889, source: 'youtube', url_or_id: 'long_1' },
      { title: 'Mac DeMarco Top Of The Music Hits 2024 - Most Popular Hits Playlist', artist: 'Love Songs', album: 'Mix', duration_secs: 1617, source: 'youtube', url_or_id: 'long_2' },
      { title: 'Chamber Of Reflection', artist: 'Mac DeMarco', album: 'Salad Days', duration_secs: 232, source: 'youtube', url_or_id: 'mac_1' },
      { title: 'No Other Heart', artist: 'Mac DeMarco', album: 'Another One', duration_secs: 173, source: 'youtube', url_or_id: 'mac_2' },
      { title: 'Ode To Viceroy', artist: 'Mac DeMarco', album: '2', duration_secs: 233, source: 'youtube', url_or_id: 'mac_3' },
    ];
    const filtered = filterOutPlaylistCompilations(rawWithCompilations);
    expect(filtered.map((t) => t.url_or_id)).toEqual(['mac_1', 'mac_2', 'mac_3']);

    const combined = buildCombinedArtistMix({
      primaryArtist: { artist: 'Mac DeMarco', avatar: 'https://example.com/mac.jpg' },
      companionArtists: [
        { artist: 'Joji', avatar: 'https://example.com/joji.jpg' },
        { artist: '88rising', avatar: 'https://example.com/88.jpg' },
      ],
      tracksByArtist: [
        { artist: 'Mac DeMarco', tracks: rawWithCompilations },
        {
          artist: 'Joji',
          tracks: [
            { title: 'Slow Dancing in the Dark', artist: 'Joji', album: 'BALLADS 1', duration_secs: 209, source: 'youtube', url_or_id: 'joji_1' },
            { title: 'Glimpse of Us', artist: 'Joji', album: 'SMITHEREENS', duration_secs: 233, source: 'youtube', url_or_id: 'joji_2' },
          ],
        },
        {
          artist: '88rising',
          tracks: [
            { title: 'Midsummer Madness', artist: '88rising', album: 'Head in the Clouds', duration_secs: 280, source: 'youtube', url_or_id: '88_1' },
          ],
        },
      ],
      language: 'vi',
    });

    expect(combined.artist).toBe('Mac DeMarco, Joji, 88rising');
    expect(combined.title).toBe('Mac DeMarco Top Mix');
    expect(combined.description).toContain('Joji');
    expect(combined.description).toContain('88rising');
    expect(combined.tracks.slice(0, 4).map((t) => t.url_or_id)).toEqual([
      'mac_1',
      'mac_2',
      'joji_1',
      '88_1',
    ]);

    expect(homeSource).toContain('soloArtistsScrollRef');
    expect(homeSource).toContain('Your top mix');
    expect(homeSource).toContain('handleOpenCombinedArtistMix');
    expect(homeSource.indexOf('soloArtistsScrollRef')).toBeLessThan(homeSource.indexOf('Your top mix'));
  });

  it('places Spytify logo in top-left and rank pill in bottom-right of Top 10 cards with forceRefresh wired', () => {
    expect(homeSource).toContain('fetchTrending(activeCategory, true)');
    const topLeftIdx = homeSource.indexOf('Top-Left Spytify Logo Badge');
    const bottomRightIdx = homeSource.indexOf('Bottom-Right Rank Pill');
    expect(topLeftIdx).toBeGreaterThan(-1);
    expect(bottomRightIdx).toBeGreaterThan(topLeftIdx);
    const topLeftSnippet = homeSource.slice(topLeftIdx, topLeftIdx + 400);
    const bottomRightSnippet = homeSource.slice(bottomRightIdx, bottomRightIdx + 700);
    expect(topLeftSnippet).toContain('top-2.5 left-2.5');
    expect(topLeftSnippet).toContain('<SpyJamIcon');
    expect(bottomRightSnippet).toContain('bottom-2.5 right-2.5');
    expect(bottomRightSnippet).toContain('#{rank}');
  });

  it('persists selectedAlbumId and view scroll position across tab switches', () => {
    expect(albumsViewSource).toContain('selectedAlbumId?: string | null');
    expect(albumsViewSource).toContain('onSelectAlbumId?: (albumId: string | null) => void');
    expect(appSource).toContain('selectedAlbumId={selectedAlbumId}');
    expect(appSource).toContain('onSelectAlbumId={setSelectedAlbumId}');
    expect(appSource).toContain('viewScrollTopsRef');
  });

  it('synchronizes Browse Categories, Weekly/Daily Mix, Artist Mix, and recent views across all 5 languages', () => {
    const languages: LanguageCode[] = ['vi', 'en-US', 'ja', 'zh-CN', 'ko'];
    const baseDate = new Date(2026, 4, 14);
    const favs: Track[] = [
      { id: 'f1', title: 'Fav Track', artist: 'Sơn Tùng M-TP', album: 'Album', duration_secs: 210, path_or_url: 'fav_vid_1', source: 'youtube' },
    ];

    // All 5 languages produce distinct localized copy (not falling back to Vietnamese when non-vi)
    const weeklyByLang = Object.fromEntries(
      languages.map((lang) => [
        lang,
        buildWeeklyMixAlbums({
          history: [],
          favorites: favs,
          recentArtists: [{ artist: 'Sơn Tùng M-TP', count: 5 }],
          curatedByCategory: SAMPLE_CURATED,
          language: lang,
          now: baseDate,
        }),
      ])
    ) as Record<LanguageCode, ReturnType<typeof buildWeeklyMixAlbums>>;

    const dailyByLang = Object.fromEntries(
      languages.map((lang) => [
        lang,
        buildDailyMixAlbums({
          history: [],
          favorites: favs,
          recentArtists: [{ artist: 'Sơn Tùng M-TP', count: 5 }],
          curatedByCategory: SAMPLE_CURATED,
          language: lang,
          now: baseDate,
        }),
      ])
    ) as Record<LanguageCode, ReturnType<typeof buildDailyMixAlbums>>;

    expect(new Set(languages.map((lang) => weeklyByLang[lang][0].weekLabel)).size).toBe(5);
    expect(new Set(languages.map((lang) => dailyByLang[lang][0].weekLabel)).size).toBe(5);
    expect(new Set(languages.map((lang) => weeklyByLang[lang][1].title)).size).toBe(5);
    expect(new Set(languages.map((lang) => dailyByLang[lang][1].title)).size).toBe(5);

    for (const item of BROWSE_CATEGORIES) {
      for (const lang of languages) {
        expect(getBrowseCategoryLabel(item, lang).trim().length).toBeGreaterThan(0);
      }
      if (item.id === 'charts') {
        expect(new Set(languages.map((lang) => getBrowseCategoryLabel(item, lang))).size).toBe(5);
      }
    }

    const mixDescriptions = languages.map((lang) =>
      buildCombinedArtistMix({
        primaryArtist: { artist: 'Mac DeMarco' },
        companionArtists: [{ artist: 'Joji' }],
        tracksByArtist: [{ artist: 'Mac DeMarco', tracks: SAMPLE_CURATED.usuk }],
        language: lang,
      }).description
    );
    expect(new Set(mixDescriptions).size).toBe(5);

    expect(homeSource).not.toContain("language === 'vi'");
    expect(searchSource).not.toContain("language === 'vi'");
    expect(libraryAlbumSource).not.toContain("language === 'vi'");
    expect(artistMixModalSource).not.toContain("language === 'vi'");
  });

  it('uses smoky obsidian backdrop on Hero Billboard, Square Artist Mix posters, and decouples Your top mix', () => {
    expect(homeSource).toContain('bg-[#07070a]/80 backdrop-blur-2xl');

    const heroStart = homeSource.indexOf('HERO SHOWCASE BILLBOARD');
    const soloStart = artistShelfSource.indexOf('ref={scrollRef}');
    const topMixStart = homeSource.indexOf('Your top mix');
    expect(heroStart).toBeGreaterThan(-1);
    expect(soloStart).toBeGreaterThan(-1);
    expect(topMixStart).toBeGreaterThan(-1);

    // Hero markup now lives in home/HeroCarousel.tsx after the component split.
    const heroSnippet = heroCarouselSource;
    expect(heroSnippet).toContain('handleOpenArtistMix(artist, cardPaletteHex)');
    expect(heroSnippet).not.toContain('handleOpenCombinedArtistMix');

    // Artist shelf markup now lives in home/ArtistShelf.tsx after the split.
    const soloSnippet = artistShelfSource;
    expect(soloSnippet).toContain('relative w-full aspect-square rounded-xl overflow-hidden');
    expect(soloSnippet).toContain('<SpyJamIcon');
    expect(soloSnippet).toMatch(/\{artistItem\.artist\}\s*<\/p>/);
    expect(soloSnippet).toContain('onPlayArtistMixDirect(artistItem, cardAccentHex)');

    const topMixSnippet = homeSource.slice(topMixStart, topMixStart + 2500);
    expect(topMixSnippet).not.toContain('setHeroIndex(idx)');
  });

  it('removes standalone Anime OST tag and unifies J-Pop & Anime across 5 languages', () => {
    expect(homeSource).not.toContain("id: 'anime'");
    expect(homeSource).not.toContain('trending.tagAnime');
    expect(homeSource).toContain("id: 'jpop'");
    expect(homeSource).toContain('trending.tagJpop');

    const expected: Record<LanguageCode, RegExp> = {
      vi: /J-Pop & Anime/i,
      'en-US': /J-Pop & Anime/i,
      ja: /J-Pop.*アニメ/,
      'zh-CN': /J-Pop.*动漫/,
      ko: /J-Pop.*애니/,
    };
    for (const [lang, pattern] of Object.entries(expected) as [LanguageCode, RegExp][]) {
      expect(getTranslation(lang, 'trending.tagJpop')).toMatch(pattern);
    }
  });

  it('provides genre & live trending tags without hardcoded artists for YouTube, SoundCloud, and Audius', () => {
    const languages: LanguageCode[] = ['vi', 'en-US', 'ja', 'zh-CN', 'ko'];
    const platforms: OnlinePlatformKey[] = ['youtube', 'soundcloud', 'audius'];
    const bannedArtists = ['Sơn Tùng', 'Alan Walker', 'YOASOBI', 'The Weeknd', 'Phùng Khánh Linh', 'RPT Orijinn'];

    for (const platform of platforms) {
      const trendingLabels = languages.map((lang) => {
        const tags = getPlatformQuickTags(platform, lang, 2026);
        expect(tags.length).toBeGreaterThanOrEqual(6);
        expect(tags[0].isTrending).toBe(true);
        expect(tags[0].trendingCategory).toBeTruthy();

        for (const tag of tags) {
          expect(tag.label.trim().length).toBeGreaterThan(0);
          expect(tag.query.trim().length).toBeGreaterThan(0);
          for (const artist of bannedArtists) {
            expect(tag.label).not.toContain(artist);
            expect(tag.query).not.toContain(artist);
          }
        }
        return tags[0].label;
      });
      expect(new Set(trendingLabels).size).toBe(5);
    }

    expect(appSource).toContain('getPlatformQuickTags');
  });

  it('replaces native browser/OS alert() dialogs with smoky obsidian FeatureNoticeModal across 5 languages', () => {
    expect(featureNoticeModalSource).toContain('bg-[#0a0a0a]/92 backdrop-blur-2xl');
    expect(featureNoticeModalSource).toContain("coming_soon'");
    expect(featureNoticeModalSource).toContain('createPortal');
    expect(featureNoticeModalSource).toContain('pickLang');

    expect(profileViewSource).not.toMatch(/\balert\(/);
    expect(communityViewSource).not.toMatch(/\balert\(/);
    expect(profileViewSource).toContain('<FeatureNoticeModal');
    expect(communityViewSource).toContain('<FeatureNoticeModal');
  });

  it('rejects blank Deezer placeholders and resolves valid portrait URLs including Coldplay', () => {
    for (const [artist, url] of Object.entries(POPULAR_ARTIST_AVATARS)) {
      expect(isValidArtistAvatarUrl(url), `Invalid avatar for ${artist}`).toBe(true);
    }
    expect(
      isValidArtistAvatarUrl('https://cdn-images.dzcdn.net/images/artist/8f8e02d4fb425d5d852928509b575791/500x500-000000-80-0-0.jpg')
    ).toBe(false);
    expect(
      isValidArtistAvatarUrl('https://cdn-images.dzcdn.net/images/artist//500x500-000000-80-0-0.jpg')
    ).toBe(false);
    expect(getOrResolveArtistAvatar('Coldplay')).toContain('3087954bca22f306324912e5ac8375c3');
  });

  it('keeps opened Solo Artist & Your Top Mix modal covers synced with the clicked card artwork', () => {
    expect(homeSource).toContain('cover_art: artistItem.avatar || mix.cover_art || cleanedTracks[0]?.thumbnail || null');
    expect(artistMixModalSource).toContain('mix.card_palette_hex');
    expect(artistMixModalSource).toContain('mix.companion_avatars');
    expect(artistMixModalSource).toContain('<SpyJamIcon');
    expect(artistMixModalSource).toContain('{mix.title}');

    const topMix = buildCombinedArtistMix({
      primaryArtist: { artist: 'Joji', avatar: 'https://example.com/joji.jpg' },
      companionArtists: [
        { artist: '88rising', avatar: 'https://example.com/88.jpg' },
        { artist: 'Mac DeMarco', avatar: 'https://example.com/mac.jpg' },
      ],
      tracksByArtist: [{ artist: 'Joji', tracks: SAMPLE_CURATED.usuk }],
      language: 'vi',
      cardPaletteHex: '#ff9e7d',
    });
    expect(topMix.cover_art).toBe('https://example.com/joji.jpg');
    expect(topMix.card_palette_hex).toBe('#ff9e7d');
    expect(topMix.companion_avatars).toEqual([
      'https://example.com/88.jpg',
      'https://example.com/mac.jpg',
    ]);
  });

  it('starts Weekly Mix at Week 1 for newly created users and increments each Monday', () => {
    const store = new Map<string, string>();
    vi.stubGlobal('localStorage', {
      getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
      setItem: (k: string, v: string) => {
        store.set(k, String(v));
      },
      removeItem: (k: string) => {
        store.delete(k);
      },
      clear: () => {
        store.clear();
      },
    });

    const thursdayCreated = new Date(2026, 11, 10); // Dec 10, 2026 (ISO week 50)
    const firstVisitMixes = buildWeeklyMixAlbums({
      history: [],
      favorites: [],
      recentArtists: [],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: thursdayCreated,
      userKey: 'usr_brand_new_1',
    });
    expect(firstVisitMixes[0].weekLabel).toBe('Tuần 1 • Làm mới Thứ 2');

    // Sunday of the same week stays Tuần 1
    expect(
      getUserWeeklyMixWeekNumber({
        now: new Date(2026, 11, 13),
        userKey: 'usr_brand_new_1',
      })
    ).toBe(1);

    // Next Monday advances to Tuần 2
    expect(
      getUserWeeklyMixWeekNumber({
        now: new Date(2026, 11, 14),
        userKey: 'usr_brand_new_1',
      })
    ).toBe(2);

    // Following Monday advances to Tuần 3
    expect(
      getUserWeeklyMixWeekNumber({
        now: new Date(2026, 11, 21),
        userKey: 'usr_brand_new_1',
      })
    ).toBe(3);

    // A separate new user starts fresh at Tuần 1 on Dec 21
    const secondUserMixes = buildWeeklyMixAlbums({
      history: [],
      favorites: [],
      recentArtists: [],
      curatedByCategory: SAMPLE_CURATED,
      language: 'vi',
      now: new Date(2026, 11, 21),
      userKey: 'usr_brand_new_2',
    });
    expect(secondUserMixes[0].weekLabel).toBe('Tuần 1 • Làm mới Thứ 2');

    vi.unstubAllGlobals();
  });
});

describe('auto mixes contain songs only', () => {
  it('rejects live streams, 24/7 radio and non-music uploads', () => {
    const base = {
      artist: 'Someone',
      album: 'Some Album',
      source: 'youtube' as const,
      url_or_id: 'x1',
      thumbnail: null,
    };

    expect(
      isMusicOnlyMixItem({
        ...base,
        title: 'lofi hip hop radio 📚 beats to relax/study to',
        duration_secs: 0,
      })
    ).toBe(false);

    expect(
      isMusicOnlyMixItem({
        ...base,
        title: 'Christmas Lofi Radio 24/7',
        duration_secs: 3600,
      })
    ).toBe(false);

    expect(
      isMusicOnlyMixItem({
        ...base,
        title: 'Stream VOD — Kai Cenat',
        duration_secs: 7200,
        is_live: true,
      })
    ).toBe(false);

    expect(
      isMusicOnlyMixItem({
        ...base,
        title: 'Die With A Smile',
        album: 'Billboard Hot 100',
        duration_secs: 252,
      })
    ).toBe(true);
  });
});
