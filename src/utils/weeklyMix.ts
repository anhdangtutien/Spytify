import { ArtistMix, SearchResult, Track, TrackSource } from '../types';
import { isTrackLiveBroadcast } from './liveTrack';
import { LanguageCode } from '../locales/i18n';
import { invoke } from '@tauri-apps/api/core';

export interface WeeklyMixAlbum extends ArtistMix {
  id: string;
  mixNumber: string;
  badge: string;
  subtitle: string;
  artistsCaption: string;
  weekLabel: string;
  accentHex: string;
  heroCover: string | null;
  mosaicCovers: string[];
}

const CHILL_CATEGORIES = ['cortisol', 'lofi', 'working', 'acoustic', 'nightdrive'] as const;
const ENERGY_CATEGORIES = ['nightdrive', 'gym', 'lockin', 'edm', 'hiphop', 'phonk'] as const;

const CHILL_KEYWORDS = [
  'lofi',
  'lo-fi',
  'chill',
  'acoustic',
  'piano',
  'ambient',
  'sleep',
  'study',
  'focus',
  'rain',
  'ballad',
  'jazz',
  'cortisol',
];

const ENERGY_KEYWORDS = [
  'remix',
  'phonk',
  'edm',
  'trap',
  'drill',
  'gym',
  'workout',
  'drive',
  'night',
  'club',
  'house',
  'rock',
  'rap',
];

const VALID_SOURCES = new Set<TrackSource>(['local', 'youtube', 'soundcloud', 'audius']);

function normalizeSource(raw: unknown): TrackSource {
  const s = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  return VALID_SOURCES.has(s as TrackSource) ? (s as TrackSource) : 'youtube';
}

// Auto-generated mixes (Daily/Weekly/Top Mix) must contain real songs only:
// no live broadcasts, 24/7 radio streams, podcasts or full-album uploads.
const NON_MUSIC_MARKERS = [
  'live stream',
  'livestream',
  'trực tiếp',
  '24/7',
  'lofi hip hop radio',
  'live radio',
  'radio 📚',
  'podcast',
  'full album',
  'full soundtrack',
];
export function isMusicOnlyMixItem(item: SearchResult | null | undefined): item is SearchResult {
  if (!item || !item.title) return false;
  if (item.is_live === true) return false;
  const markerText = `${item.title} ${item.album || ''}`.toLowerCase();
  if (NON_MUSIC_MARKERS.some(marker => markerText.includes(marker))) return false;
  return !isTrackLiveBroadcast({
    title: item.title,
    artist: item.artist || '',
    album: item.album || '',
    duration_secs: item.duration_secs || 0,
    source: item.source || 'youtube',
  } as Track);
}

function normalizeKeyPart(val?: string | null): string {
  return String(val || '')
    .toLowerCase()
    .replace(/\s+/g, ' ')
    .trim();
}

function getTrackKeys(item: { url_or_id?: string; title?: string; artist?: string }): {
  idKey: string;
  titleKey: string;
} {
  return {
    idKey: normalizeKeyPart(item.url_or_id),
    titleKey: `${normalizeKeyPart(item.title)}::${normalizeKeyPart(item.artist)}`,
  };
}

/**
 * Computes Monday-based ISO 8601 week key (`YYYY-Www`) and week number.
 */
export function getIsoWeekInfo(date: Date = new Date()): { weekKey: string; weekNumber: number } {
  const utc = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
  const dayNum = utc.getUTCDay() || 7; // Monday = 1, Sunday = 7
  utc.setUTCDate(utc.getUTCDate() + 4 - dayNum);
  const isoYear = utc.getUTCFullYear();
  const yearStart = new Date(Date.UTC(isoYear, 0, 1));
  const weekNumber = Math.ceil(((utc.getTime() - yearStart.getTime()) / 86_400_000 + 1) / 7);
  const padded = String(weekNumber).padStart(2, '0');
  return {
    weekKey: `${isoYear}-W${padded}`,
    weekNumber,
  };
}

const WEEKLY_MIX_ORIGIN_STORAGE_PREFIX = 'spytify_weekly_mix_origin_';

/**
 * Returns local midnight timestamp (ms) of the Monday for the week containing `date`.
 */
export function getLocalMondayStartMs(date: Date = new Date()): number {
  const local = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const dayNum = local.getDay() || 7; // Monday = 1, Sunday = 7
  local.setDate(local.getDate() - (dayNum - 1));
  return local.getTime();
}

/**
 * Formats the local Monday date (`YYYY-MM-DD`) for storing a user's first Weekly Mix week.
 */
export function getLocalMondayKey(date: Date = new Date()): string {
  const monday = new Date(getLocalMondayStartMs(date));
  const y = monday.getFullYear();
  const m = String(monday.getMonth() + 1).padStart(2, '0');
  const d = String(monday.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function parseLocalDateKey(raw?: string | null): Date | null {
  const trimmed = String(raw || '').trim();
  if (!trimmed) return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(trimmed);
  if (match) {
    const parsed = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
    return Number.isNaN(parsed.getTime()) ? null : parsed;
  }
  const parsed = new Date(trimmed);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

/**
 * Computes relative Weekly Mix week number (starting at 1 when first created,
 * incrementing every Monday thereafter) persisted per user in localStorage.
 */
export function getUserWeeklyMixWeekNumber(params?: {
  now?: Date;
  userKey?: string | null;
  originDate?: Date | string | null;
}): number {
  const now = params?.now ?? new Date();
  const currentMondayMs = getLocalMondayStartMs(now);
  let originMondayMs: number | null = null;

  if (params?.originDate instanceof Date) {
    if (!Number.isNaN(params.originDate.getTime())) {
      originMondayMs = getLocalMondayStartMs(params.originDate);
    }
  } else if (typeof params?.originDate === 'string') {
    const parsed = parseLocalDateKey(params.originDate);
    if (parsed) {
      originMondayMs = getLocalMondayStartMs(parsed);
    }
  }

  if (originMondayMs === null) {
    const cleanKey = String(params?.userKey || '').trim().toLowerCase() || 'guest';
    const storageKey = `${WEEKLY_MIX_ORIGIN_STORAGE_PREFIX}${cleanKey}`;
    try {
      if (typeof localStorage !== 'undefined') {
        const stored = localStorage.getItem(storageKey);
        const parsedStored = parseLocalDateKey(stored);
        if (parsedStored) {
          originMondayMs = getLocalMondayStartMs(parsedStored);
        } else {
          localStorage.setItem(storageKey, getLocalMondayKey(now));
          originMondayMs = currentMondayMs;
        }
      }
    } catch {}
  }

  if (originMondayMs === null) {
    return 1;
  }

  const weeksElapsed = Math.round((currentMondayMs - originMondayMs) / (7 * 86_400_000));
  return Math.max(1, weeksElapsed + 1);
}

/**
 * Computes real-time local calendar day info (`YYYY-MM-DD`) for Daily Mix rotation at 00:00.
 */
export function getLocalDayInfo(date: Date = new Date()): {
  dayKey: string;
  dayNumber: number;
  monthNumber: number;
  dayLabelVi: string;
  dayLabelEn: string;
  dayLabelJa: string;
  dayLabelZh: string;
  dayLabelKo: string;
} {
  const year = date.getFullYear();
  const monthNumber = date.getMonth() + 1;
  const dayNumber = date.getDate();
  const mm = String(monthNumber).padStart(2, '0');
  const dd = String(dayNumber).padStart(2, '0');
  return {
    dayKey: `${year}-${mm}-${dd}`,
    dayNumber,
    monthNumber,
    dayLabelVi: `Hôm nay ${dd}/${mm} • Làm mới 00:00`,
    dayLabelEn: `Today ${mm}/${dd} • Refreshes 00:00`,
    dayLabelJa: `今日 ${mm}/${dd} • 00:00 更新`,
    dayLabelZh: `今天 ${mm}/${dd} • 00:00 更新`,
    dayLabelKo: `오늘 ${mm}/${dd} • 00:00 갱신`,
  };
}

function hashSeed(input: string): number {
  let h = 2166136261;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

function seededShuffle<T>(items: readonly T[], seedInput: string): T[] {
  const arr = [...items];
  let state = hashSeed(seedInput) || 1;
  for (let i = arr.length - 1; i > 0; i--) {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    const j = state % (i + 1);
    const tmp = arr[i];
    arr[i] = arr[j];
    arr[j] = tmp;
  }
  return arr;
}

function trackToSearchResult(t: Track): SearchResult | null {
  const urlOrId = String(t?.path_or_url || t?.id || '').trim();
  const title = String(t?.title || '').trim();
  if (!urlOrId || !title) return null;
  return {
    title,
    artist: String(t.artist || 'Unknown Artist').trim() || 'Unknown Artist',
    album: String(t.album || 'Weekly Mix').trim() || 'Weekly Mix',
    duration_secs: Number.isFinite(Number(t.duration_secs)) ? Math.max(0, Number(t.duration_secs)) : 200,
    source: normalizeSource(t.source),
    url_or_id: urlOrId,
    thumbnail: t.cover_art || (t as unknown as { thumbnail?: string | null }).thumbnail || null,
  };
}

function historyToSearchResult(h: Record<string, unknown>): SearchResult | null {
  let parsedJson: Record<string, unknown> | null = null;
  if (h?.track_json) {
    try {
      parsedJson =
        typeof h.track_json === 'string'
          ? (JSON.parse(h.track_json) as Record<string, unknown>)
          : (h.track_json as Record<string, unknown>);
    } catch {
      parsedJson = null;
    }
  }
  const urlOrId = String(
    h?.path_or_url || parsedJson?.path_or_url || parsedJson?.url_or_id || h?.track_id || ''
  ).trim();
  const title = String(h?.track_title || parsedJson?.title || '').trim();
  if (!urlOrId || !title) return null;

  const thumbnail =
    (typeof parsedJson?.thumbnail === 'string' && parsedJson.thumbnail) ||
    (typeof parsedJson?.cover_art === 'string' && parsedJson.cover_art) ||
    (typeof parsedJson?.album_art_url === 'string' && parsedJson.album_art_url) ||
    (typeof h?.cover_art === 'string' && h.cover_art) ||
    null;

  return {
    title,
    artist: String(h?.artist || parsedJson?.artist || 'Unknown Artist').trim() || 'Unknown Artist',
    album: String(parsedJson?.album || 'Weekly Replay').trim() || 'Weekly Replay',
    duration_secs: Number.isFinite(Number(h?.duration_secs ?? parsedJson?.duration_secs))
      ? Math.max(0, Number(h?.duration_secs ?? parsedJson?.duration_secs))
      : 200,
    source: normalizeSource(h?.source ?? parsedJson?.source),
    url_or_id: urlOrId,
    thumbnail,
  };
}

function dedupeResults(items: SearchResult[], limit = 16): SearchResult[] {
  const seenIds = new Set<string>();
  const seenTitles = new Set<string>();
  const out: SearchResult[] = [];
  for (const item of items) {
    if (!item || !item.url_or_id || !item.title) continue;
    const { idKey, titleKey } = getTrackKeys(item);
    if (seenIds.has(idKey) || seenTitles.has(titleKey)) continue;
    seenIds.add(idKey);
    seenTitles.add(titleKey);
    out.push(item);
    if (out.length >= limit) break;
  }
  return out;
}

function collectMosaicCovers(tracks: SearchResult[]): string[] {
  const covers: string[] = [];
  const seen = new Set<string>();
  for (const t of tracks) {
    const thumb = typeof t.thumbnail === 'string' ? t.thumbnail.trim() : '';
    if (!thumb || seen.has(thumb)) continue;
    seen.add(thumb);
    covers.push(thumb);
    if (covers.length >= 4) break;
  }
  return covers;
}

function pickDistinctHeroCover(
  tracks: SearchResult[],
  usedCovers: Set<string>,
  fallbackPool: (string | undefined | null)[] = []
): string | null {
  const candidates: string[] = [];
  for (const t of tracks) {
    const thumb = typeof t.thumbnail === 'string' ? t.thumbnail.trim() : '';
    if (thumb) candidates.push(thumb);
  }
  for (const extra of fallbackPool) {
    const url = typeof extra === 'string' ? extra.trim() : '';
    if (url) candidates.push(url);
  }
  for (const c of candidates) {
    if (!usedCovers.has(c)) {
      usedCovers.add(c);
      return c;
    }
  }
  return candidates[0] || null;
}

function extractPrimaryArtistName(rawArtist?: string | null): string {
  const cleaned = String(rawArtist || '')
    .split(',')[0]
    .split('&')[0]
    .split(/ x | ft\.?| feat\.?/i)[0]
    .trim();
  if (!cleaned || cleaned.toLowerCase().includes('unknown')) return '';
  return cleaned;
}

function formatArtistsCaption(tracks: SearchResult[], language: LanguageCode): string {
  const names: string[] = [];
  const seen = new Set<string>();
  for (const t of tracks) {
    const name = extractPrimaryArtistName(t.artist);
    if (!name) continue;
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    names.push(name);
    if (names.length >= 3) break;
  }
  if (names.length === 0) {
    return pickWeeklyText(
      language,
      'Tuyển chọn cá nhân hóa hàng tuần',
      'Personalized weekly selections',
      '毎週のパーソナライズ選曲',
      '每周个性化精选',
      '맞춤형 주간 추천 트랙'
    );
  }
  const joined = names.join(', ');
  return pickWeeklyText(
    language,
    `${joined} và nhiều hơn nữa`,
    `${joined} and more`,
    `${joined} ほか`,
    `${joined} 等更多`,
    `${joined} 외 다수`
  );
}

function matchesArtistList(artistName: string, artistTargets: string[]): boolean {
  const lower = artistName.toLowerCase();
  return artistTargets.some((target) => {
    const clean = target.toLowerCase().trim();
    return clean.length >= 2 && (lower.includes(clean) || clean.includes(lower));
  });
}

function pickWeeklyText(
  lang: LanguageCode,
  vi: string,
  en: string,
  ja?: string,
  zh?: string,
  ko?: string
): string {
  if (lang === 'vi') return vi;
  if (lang === 'ja') return ja || en;
  if (lang === 'zh-CN') return zh || en;
  if (lang === 'ko') return ko || en;
  return en;
}

export interface BuildWeeklyMixParams {
  history: Record<string, unknown>[];
  favorites: Track[];
  recentArtists: Array<{ artist: string; avatar?: string; count?: number }>;
  curatedByCategory: Record<string, SearchResult[]>;
  language: LanguageCode;
  now?: Date;
  userKey?: string | null;
  originDate?: Date | string | null;
}

export function buildMixPools(params: BuildWeeklyMixParams) {
  const { history, favorites, recentArtists, curatedByCategory } = params;
  const favResults = (Array.isArray(favorites) ? favorites : [])
    .map(trackToSearchResult)
    .filter((r): r is SearchResult => r !== null)
    .filter(isMusicOnlyMixItem);

  const historyResults: SearchResult[] = [];
  const playFreqMap = new Map<string, { item: SearchResult; count: number }>();
  for (const raw of Array.isArray(history) ? history : []) {
    const item = historyToSearchResult(raw);
    if (!item || !isMusicOnlyMixItem(item)) continue;
    historyResults.push(item);
    const { titleKey } = getTrackKeys(item);
    const existing = playFreqMap.get(titleKey);
    if (existing) {
      existing.count += 1;
      if (!existing.item.thumbnail && item.thumbnail) {
        existing.item.thumbnail = item.thumbnail;
      }
    } else {
      playFreqMap.set(titleKey, { item, count: 1 });
    }
  }

  const knownIdKeys = new Set<string>();
  const knownTitleKeys = new Set<string>();
  for (const item of [...favResults, ...historyResults]) {
    const keys = getTrackKeys(item);
    if (keys.idKey) knownIdKeys.add(keys.idKey);
    if (keys.titleKey) knownTitleKeys.add(keys.titleKey);
  }

  const allCuratedPool = dedupeResults(Object.values(curatedByCategory || {}).flat().filter(isMusicOnlyMixItem), 140);
  const topArtistNames = (recentArtists || []).slice(0, 8).map((a) => a.artist).filter(Boolean);
  const tasteCurated = allCuratedPool.filter((t) => matchesArtistList(t.artist, topArtistNames));

  const freshCandidates = allCuratedPool.filter((t) => {
    const { idKey, titleKey } = getTrackKeys(t);
    return !knownIdKeys.has(idKey) && !knownTitleKeys.has(titleKey);
  });
  const discoverySource = freshCandidates.length >= 6 ? freshCandidates : allCuratedPool;

  const replayRanked = Array.from(playFreqMap.values())
    .sort((a, b) => b.count - a.count)
    .map((entry) => entry.item);

  const chillCuratedPool = dedupeResults(
    CHILL_CATEGORIES.flatMap((cat) => curatedByCategory?.[cat] || []).filter(isMusicOnlyMixItem),
    60
  );
  const chillUserPool = [...favResults, ...historyResults].filter((t) => {
    const combined = `${t.title} ${t.artist} ${t.album}`.toLowerCase();
    return CHILL_KEYWORDS.some((kw) => combined.includes(kw));
  });

  const energyCuratedPool = dedupeResults(
    ENERGY_CATEGORIES.flatMap((cat) => curatedByCategory?.[cat] || []).filter(isMusicOnlyMixItem),
    60
  );
  const energyUserPool = [...favResults, ...historyResults].filter((t) => {
    const combined = `${t.title} ${t.artist} ${t.album}`.toLowerCase();
    return ENERGY_KEYWORDS.some((kw) => combined.includes(kw));
  });

  return {
    favResults,
    historyResults,
    allCuratedPool,
    topArtistNames,
    tasteCurated,
    discoverySource,
    replayRanked,
    chillCuratedPool,
    chillUserPool,
    energyCuratedPool,
    energyUserPool,
    artistHighlight: topArtistNames.slice(0, 2).join(' & '),
  };
}

/**
 * Native (Rust) variant of `buildMixPools` — same filtering/ranking, run in
 * the Rust core. Falls back to the JS implementation for the web build or when
 * the invoke fails, so mix results never disappear.
 */
export async function buildMixPoolsNative(
  params: BuildWeeklyMixParams
): Promise<ReturnType<typeof buildMixPools>> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return buildMixPools(params);
  try {
    return await invoke<ReturnType<typeof buildMixPools>>('build_mix_pools', {
      history: params.history || [],
      favorites: params.favorites || [],
      curatedByCategory: params.curatedByCategory || {},
      recentArtists: params.recentArtists || [],
    });
  } catch {
    return buildMixPools(params);
  }
}


export interface MixSelectionPlanEntry {
  tracks: SearchResult[];
  heroCover: string | null;
  mosaicCovers: string[];
}

export interface MixSelectionPlan {
  mixes: MixSelectionPlanEntry[];
}

/**
 * One native pass that shuffles/dedupes the weekly or daily mix pools and picks
 * hero/mosaic covers in Rust. JS keeps the localized text templates.
 */
export async function buildMixPlanNative(
  params: BuildWeeklyMixParams,
  pools: ReturnType<typeof buildMixPools>,
  series: 'weekly' | 'daily'
): Promise<MixSelectionPlan | null> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return null;
  try {
    const seedBase =
      series === 'daily' ? getLocalDayInfo(params.now ?? new Date()).dayKey : getIsoWeekInfo(params.now ?? new Date()).weekKey;
    const plan = await invoke<MixSelectionPlan>('build_mix_plan', {
      pools,
      series,
      seedBase,
      curatedByCategory: params.curatedByCategory || {},
      recentAvatars: (params.recentArtists || []).slice(0, 7).map(artist => artist?.avatar ?? null),
    });
    if (!plan || !Array.isArray(plan.mixes) || plan.mixes.length < 7) return null;
    return plan;
  } catch {
    return null;
  }
}
export async function buildWeeklyMixAlbumsNative(params: BuildWeeklyMixParams): Promise<WeeklyMixAlbum[]> {
  const pools = await buildMixPoolsNative(params);
  const plan = await buildMixPlanNative(params, pools, 'weekly');
  return buildWeeklyMixAlbums(params, pools, plan);
}

export async function buildDailyMixAlbumsNative(params: BuildWeeklyMixParams): Promise<WeeklyMixAlbum[]> {
  const pools = await buildMixPoolsNative(params);
  const plan = await buildMixPlanNative(params, pools, 'daily');
  return buildDailyMixAlbums(params, pools, plan);
}

/**
 * Builds 5 personalized Weekly Mix Albums (`01`..`05`) that stay deterministic for
 * the current ISO week and rotate automatically every Monday.
 */
export function buildWeeklyMixAlbums(params: BuildWeeklyMixParams, poolsParam?: ReturnType<typeof buildMixPools>, plan?: MixSelectionPlan | null): WeeklyMixAlbum[] {
  const { recentArtists, language, now } = params;
  const { weekKey } = getIsoWeekInfo(now);
  const displayWeekNumber = getUserWeeklyMixWeekNumber({
    now,
    userKey: params.userKey,
    originDate: params.originDate,
  });
  const weekLabel = pickWeeklyText(
    language,
    `Tuần ${displayWeekNumber} • Làm mới Thứ 2`,
    `Week ${displayWeekNumber} • Refreshes Mon`,
    `第${displayWeekNumber}週 • 毎週月曜更新`,
    `第${displayWeekNumber}周 • 周一更新`,
    `${displayWeekNumber}주차 • 월요일 갱신`
  );

  const pools = poolsParam ?? buildMixPools(params);
const usedHeroCovers = new Set<string>();

let tasteTracks: SearchResult[] = [];
let tasteCovers: string[] = [];
let tasteHero: string | null = null;
let discoveryTracks: SearchResult[] = [];
let discoveryCovers: string[] = [];
let discoveryHero: string | null = null;
let replayTracks: SearchResult[] = [];
let replayCovers: string[] = [];
let replayHero: string | null = null;
let chillTracks: SearchResult[] = [];
let chillCovers: string[] = [];
let chillHero: string | null = null;
let energyTracks: SearchResult[] = [];
let energyCovers: string[] = [];
let energyHero: string | null = null;
let weeklyGlobalTracks: SearchResult[] = [];
let weeklyGlobalCovers: string[] = [];
let weeklyGlobalHero: string | null = null;
let weeklyLateTracks: SearchResult[] = [];
let weeklyLateCovers: string[] = [];
let weeklyLateHero: string | null = null;

if (plan && plan.mixes.length >= 7) {
  const p = plan.mixes;
  tasteTracks = p[0].tracks; tasteCovers = p[0].mosaicCovers; tasteHero = p[0].heroCover;
  discoveryTracks = p[1].tracks; discoveryCovers = p[1].mosaicCovers; discoveryHero = p[1].heroCover;
  replayTracks = p[2].tracks; replayCovers = p[2].mosaicCovers; replayHero = p[2].heroCover;
  chillTracks = p[3].tracks; chillCovers = p[3].mosaicCovers; chillHero = p[3].heroCover;
  energyTracks = p[4].tracks; energyCovers = p[4].mosaicCovers; energyHero = p[4].heroCover;
  weeklyGlobalTracks = p[5].tracks; weeklyGlobalCovers = p[5].mosaicCovers; weeklyGlobalHero = p[5].heroCover;
  weeklyLateTracks = p[6].tracks; weeklyLateCovers = p[6].mosaicCovers; weeklyLateHero = p[6].heroCover;
} else {

  tasteTracks = dedupeResults(
    [
      ...seededShuffle([...pools.tasteCurated, ...pools.favResults], `${weekKey}:mix01:primary`).slice(0, 10),
      ...seededShuffle(pools.allCuratedPool, `${weekKey}:mix01:fill`),
    ],
    14
  );
  tasteCovers = collectMosaicCovers(tasteTracks);
  tasteHero = pickDistinctHeroCover(tasteTracks, usedHeroCovers, [recentArtists[0]?.avatar]);

  discoveryTracks = dedupeResults(
    seededShuffle(pools.discoverySource, `${weekKey}:mix02:discovery`),
    14
  );
  discoveryCovers = collectMosaicCovers(discoveryTracks);
  discoveryHero = pickDistinctHeroCover(discoveryTracks, usedHeroCovers, [recentArtists[1]?.avatar]);

  const replaySeeded = dedupeResults([...pools.replayRanked, ...pools.favResults], 14);
  replayTracks =
    replaySeeded.length >= 8
      ? replaySeeded
      : dedupeResults(
          [...replaySeeded, ...seededShuffle(pools.allCuratedPool, `${weekKey}:mix03:fill`)],
          14
        );
  replayCovers = collectMosaicCovers(replayTracks);
  replayHero = pickDistinctHeroCover(replayTracks, usedHeroCovers, [recentArtists[2]?.avatar]);

  chillTracks = dedupeResults(
    [
      ...seededShuffle(pools.chillUserPool, `${weekKey}:mix04:user`).slice(0, 6),
      ...seededShuffle(
        pools.chillCuratedPool.length > 0 ? pools.chillCuratedPool : pools.allCuratedPool,
        `${weekKey}:mix04:pool`
      ),
    ],
    14
  );
  chillCovers = collectMosaicCovers(chillTracks);
  chillHero = pickDistinctHeroCover(chillTracks, usedHeroCovers, [recentArtists[3]?.avatar]);

  energyTracks = dedupeResults(
    [
      ...seededShuffle(pools.energyUserPool, `${weekKey}:mix05:user`).slice(0, 6),
      ...seededShuffle(
        pools.energyCuratedPool.length > 0 ? pools.energyCuratedPool : pools.allCuratedPool,
        `${weekKey}:mix05:pool`
      ),
    ],
    14
  );
  energyCovers = collectMosaicCovers(energyTracks);
  energyHero = pickDistinctHeroCover(energyTracks, usedHeroCovers, [recentArtists[4]?.avatar]);

  const weeklyGlobalCats = ['vpop', 'kpop', 'jpop', 'usuk']
    .flatMap((c) => params.curatedByCategory?.[c] || [])
    .filter(isMusicOnlyMixItem);
  const weeklyGlobalPool = weeklyGlobalCats.length >= 8 ? dedupeResults(weeklyGlobalCats, 60) : pools.allCuratedPool;
  weeklyGlobalTracks = dedupeResults(
    seededShuffle(weeklyGlobalPool, `${weekKey}:mix06:global`),
    14
  );
  weeklyGlobalCovers = collectMosaicCovers(weeklyGlobalTracks);
  weeklyGlobalHero = pickDistinctHeroCover(weeklyGlobalTracks, usedHeroCovers, [recentArtists[5]?.avatar]);

  const lateNightCats = ['nightdrive', 'working', 'cortisol', 'lofi']
    .flatMap((c) => params.curatedByCategory?.[c] || [])
    .filter(isMusicOnlyMixItem);
  weeklyLateTracks = dedupeResults(
    [
      ...seededShuffle([...pools.favResults, ...pools.historyResults], `${weekKey}:mix07:user`).slice(0, 5),
      ...seededShuffle(
        lateNightCats.length >= 6 ? lateNightCats : pools.allCuratedPool,
        `${weekKey}:mix07:pool`
      ),
    ],
    14
  );
  weeklyLateCovers = collectMosaicCovers(weeklyLateTracks);
  weeklyLateHero = pickDistinctHeroCover(weeklyLateTracks, usedHeroCovers, [recentArtists[6]?.avatar]);
}

  const artistHighlight = pools.artistHighlight;

  return [
    {
      id: `weekly_mix_01_${weekKey}`,
      mixNumber: '01',
      artist: 'Weekly Mix 01',
      title: pickWeeklyText(
        language,
        'Weekly Mix 01 — Gu của bạn',
        'Weekly Mix 01',
        'Weekly Mix 01 — あなたの好み',
        'Weekly Mix 01 — 专属品位',
        'Weekly Mix 01 — 나의 취향'
      ),
      description: artistHighlight
        ? pickWeeklyText(
            language,
            `Tuyển chọn hàng tuần xoay quanh ${artistHighlight} và các nghệ sĩ hợp gu`,
            `Weekly blend tuned around ${artistHighlight}`,
            `${artistHighlight} や好みのアーティストを中心とした週間ミックス`,
            `围绕 ${artistHighlight} 与同风格艺人定制的每周混音`,
            `${artistHighlight} 및 취향이 맞는 아티스트 중심 주간 믹스`
          )
        : pickWeeklyText(
            language,
            'Danh sách trộn bài cá nhân hóa làm mới mỗi thứ Hai',
            'Personalized weekly blend refreshed every Monday',
            '毎週月曜日に更新されるパーソナライズ週間ミックス',
            '每周一自动刷新的个性化混音歌单',
            '매주 월요일 새로고침되는 맞춤형 주간 믹스'
          ),
      subtitle: pickWeeklyText(
        language,
        'Gu nghe tuần này',
        'Weekly Taste Blend',
        '今週のマイテイスト',
        '本周品位混音',
        '이번 주 취향 믹스'
      ),
      artistsCaption: formatArtistsCaption(tasteTracks, language),
      badge: 'WEEKLY MIX 01',
      weekLabel,
      accentHex: '#22e3ee',
      cover_art: tasteHero || tasteCovers[0] || recentArtists[0]?.avatar || null,
      heroCover: tasteHero,
      mosaicCovers: tasteCovers,
      track_count: tasteTracks.length,
      tracks: tasteTracks,
    },
    {
      id: `weekly_mix_02_${weekKey}`,
      mixNumber: '02',
      artist: 'Weekly Mix 02',
      title: pickWeeklyText(
        language,
        'Weekly Mix 02 — Khám phá mới',
        'Weekly Mix 02 — Discovery',
        'Weekly Mix 02 — 新しい発見',
        'Weekly Mix 02 — 每周新发现',
        'Weekly Mix 02 — 새로운 발견'
      ),
      description: pickWeeklyText(
        language,
        'Những giai điệu mới bạn chưa nghe qua, tuyển chọn riêng cho tuần này',
        'Fresh tracks you have not played yet, curated for this week',
        'まだ聴いていない新曲を今週向けに厳選',
        '为你筛选本周尚未听过的新鲜旋律',
        '아직 듣지 않은 새로운 트랙을 이번 주를 위해 엄선했어요'
      ),
      subtitle: pickWeeklyText(
        language,
        'Khám phá bài mới',
        'Fresh Discovery',
        '新曲ディスカバリー',
        '新鲜发现',
        '새 음악 발견'
      ),
      artistsCaption: formatArtistsCaption(discoveryTracks, language),
      badge: 'WEEKLY MIX 02',
      weekLabel,
      accentHex: '#e5ff4a',
      cover_art: discoveryHero || discoveryCovers[0] || null,
      heroCover: discoveryHero,
      mosaicCovers: discoveryCovers,
      track_count: discoveryTracks.length,
      tracks: discoveryTracks,
    },
    {
      id: `weekly_mix_03_${weekKey}`,
      mixNumber: '03',
      artist: 'Weekly Mix 03',
      title: pickWeeklyText(
        language,
        'Weekly Mix 03 — Nghe lại cực cuốn',
        'Weekly Mix 03 — On Replay',
        'Weekly Mix 03 — オン・リプレイ',
        'Weekly Mix 03 — 循环热播',
        'Weekly Mix 03 — 무한 반복'
      ),
      description: pickWeeklyText(
        language,
        'Tổng hợp các bài hát bạn bật nhiều nhất và yêu thích gần đây',
        'Your most-replayed tracks and recent favorites in one mix',
        'よく聴く曲と最近のお気に入りをひとつに',
        '汇聚你最近最常循环和喜爱的曲目',
        '최근 가장 많이 재생하고 좋아한 곡을 모았어요'
      ),
      subtitle: pickWeeklyText(
        language,
        'Nghe lại & yêu thích',
        'On Repeat & Favorites',
        'リピート＆お気に入り',
        '循环与红心收藏',
        '반복 재생 & 좋아요'
      ),
      artistsCaption: formatArtistsCaption(replayTracks, language),
      badge: 'WEEKLY MIX 03',
      weekLabel,
      accentHex: '#ff6355',
      cover_art: replayHero || replayCovers[0] || null,
      heroCover: replayHero,
      mosaicCovers: replayCovers,
      track_count: replayTracks.length,
      tracks: replayTracks,
    },
    {
      id: `weekly_mix_04_${weekKey}`,
      mixNumber: '04',
      artist: 'Weekly Mix 04',
      title: pickWeeklyText(
        language,
        'Weekly Mix 04 — Chill & Tập trung',
        'Weekly Mix 04 — Chill & Focus',
        'Weekly Mix 04 — チル＆集中',
        'Weekly Mix 04 — 舒缓与专注',
        'Weekly Mix 04 — 칠 & 집중'
      ),
      description: pickWeeklyText(
        language,
        'Lo-Fi, Acoustic và giai điệu thư giãn cho giờ làm việc hoặc ban đêm',
        'Lo-Fi, Acoustic, and mellow ambient tracks for work or late nights',
        '作業や夜のリラックスに最適なLo-Fi・アコースティック選曲',
        '适合工作与深夜放松的 Lo-Fi、原声与舒缓氛围旋律',
        '작업이나 늦은 밤에 어울리는 Lo-Fi, 어쿠스틱 릴랙스 트랙'
      ),
      subtitle: pickWeeklyText(
        language,
        'Chill & Tập trung',
        'Chill & Deep Focus',
        'チル＆ディープフォーカス',
        '放松与深度专注',
        '칠 & 딥 포커스'
      ),
      artistsCaption: formatArtistsCaption(chillTracks, language),
      badge: 'WEEKLY MIX 04',
      weekLabel,
      accentHex: '#f598dc',
      cover_art: chillHero || chillCovers[0] || null,
      heroCover: chillHero,
      mosaicCovers: chillCovers,
      track_count: chillTracks.length,
      tracks: chillTracks,
    },
    {
      id: `weekly_mix_05_${weekKey}`,
      mixNumber: '05',
      artist: 'Weekly Mix 05',
      title: pickWeeklyText(
        language,
        'Weekly Mix 05 — Năng lượng & Đêm muộn',
        'Weekly Mix 05 — Night Drive',
        'Weekly Mix 05 — ナイトドライブ',
        'Weekly Mix 05 — 能量与夜驰',
        'Weekly Mix 05 — 나이트 드라이브'
      ),
      description: pickWeeklyText(
        language,
        'Nhịp bass, EDM, Hip-Hop và giai điệu lái xe đêm đầy năng lượng',
        'Upbeat EDM, Hip-Hop, Workout, and Late Night Drive vibes',
        'EDM・ヒップホップ・ナイトドライブ向けのハイエナジー選曲',
        '动感 EDM、说唱与适合深夜驾驶的能量节拍',
        '신나는 EDM, 힙합, 운동 및 심야 드라이브 바이브'
      ),
      subtitle: pickWeeklyText(
        language,
        'Năng lượng & Đêm muộn',
        'Energy & Late Night',
        'エナジー＆レイトナイト',
        '高能与深夜律动',
        '에너지 & 레이트 나이트'
      ),
      artistsCaption: formatArtistsCaption(energyTracks, language),
      badge: 'WEEKLY MIX 05',
      weekLabel,
      accentHex: '#fbbf24',
      cover_art: energyHero || energyCovers[0] || null,
      heroCover: energyHero,
      mosaicCovers: energyCovers,
      track_count: energyTracks.length,
      tracks: energyTracks,
    },
    {
      id: `weekly_mix_06_${weekKey}`,
      mixNumber: '06',
      artist: 'Weekly Mix 06',
      title: pickWeeklyText(
        language,
        'Weekly Mix 06 — Tuyển chọn Á - Âu',
        'Weekly Mix 06 — Asia & Global',
        'Weekly Mix 06 — アジア＆グローバル',
        'Weekly Mix 06 — 亚欧美精选',
        'Weekly Mix 06 — 글로벌 믹스'
      ),
      description: pickWeeklyText(
        language,
        'Bản phối đa sắc màu giữa V-Pop, K-Pop, J-Pop và các hit US/UK tuần này',
        'Cross-genre mix uniting V-Pop, K-Pop, J-Pop, and US/UK hits this week',
        'V-Pop・K-Pop・J-PopとUS/UKヒットが交差する今週の選曲',
        '融合 V-Pop、K-Pop、J-Pop 与欧美热门的本周跨界混音',
        'V-Pop, K-Pop, J-Pop과 US/UK 히트곡이 어우러진 주간 믹스'
      ),
      subtitle: pickWeeklyText(
        language,
        'Tuyển chọn Á - Âu',
        'Asia & Global',
        'アジア＆グローバル',
        '亚欧美精选',
        '글로벌 히트'
      ),
      artistsCaption: formatArtistsCaption(weeklyGlobalTracks, language),
      badge: 'WEEKLY MIX 06',
      weekLabel,
      accentHex: '#60a5fa',
      cover_art: weeklyGlobalHero || weeklyGlobalCovers[0] || null,
      heroCover: weeklyGlobalHero,
      mosaicCovers: weeklyGlobalCovers,
      track_count: weeklyGlobalTracks.length,
      tracks: weeklyGlobalTracks,
    },
    {
      id: `weekly_mix_07_${weekKey}`,
      mixNumber: '07',
      artist: 'Weekly Mix 07',
      title: pickWeeklyText(
        language,
        'Weekly Mix 07 — Đêm muộn & Sâu lắng',
        'Weekly Mix 07 — Midnight Mood',
        'Weekly Mix 07 — ミッドナイト・ムード',
        'Weekly Mix 07 — 深夜氛围',
        'Weekly Mix 07 — 미드나잇 무드'
      ),
      description: pickWeeklyText(
        language,
        'Những giai điệu sâu lắng, mượt mà cho khoảnh khắc thư giãn cuối ngày',
        'Smooth, atmospheric late-night tracks to unwind after a long day',
        '一日の終わりに心地よく響く、メロウな深夜セレクト',
        '伴随深夜思绪的温柔氛围与舒缓旋律',
        '하루를 마무리하는 잔잔하고 감성적인 심야 트랙'
      ),
      subtitle: pickWeeklyText(
        language,
        'Đêm muộn & Sâu lắng',
        'Midnight Mood',
        'ミッドナイト・ムード',
        '深夜氛围',
        '미드나잇 무드'
      ),
      artistsCaption: formatArtistsCaption(weeklyLateTracks, language),
      badge: 'WEEKLY MIX 07',
      weekLabel,
      accentHex: '#34d399',
      cover_art: weeklyLateHero || weeklyLateCovers[0] || null,
      heroCover: weeklyLateHero,
      mosaicCovers: weeklyLateCovers,
      track_count: weeklyLateTracks.length,
      tracks: weeklyLateTracks,
    },
  ];
}

/**
 * Builds 5 personalized Daily Mix Albums (`01`..`05`) seeded by local calendar day (`YYYY-MM-DD`),
 * automatically rotating every midnight (`00:00`) in real-time.
 */
export function buildDailyMixAlbums(params: BuildWeeklyMixParams, poolsParam?: ReturnType<typeof buildMixPools>, plan?: MixSelectionPlan | null): WeeklyMixAlbum[] {
  const { recentArtists, curatedByCategory, language, now } = params;
  const { dayKey, dayLabelVi, dayLabelEn, dayLabelJa, dayLabelZh, dayLabelKo } = getLocalDayInfo(now);
  const dayLabel = pickWeeklyText(language, dayLabelVi, dayLabelEn, dayLabelJa, dayLabelZh, dayLabelKo);

  const pools = poolsParam ?? buildMixPools(params);
const usedHeroCovers = new Set<string>();

let todayTracks: SearchResult[] = [];
let todayCovers: string[] = [];
let todayHero: string | null = null;
let freshTracks: SearchResult[] = [];
let freshCovers: string[] = [];
let freshHero: string | null = null;
let chillTracks: SearchResult[] = [];
let chillCovers: string[] = [];
let chillHero: string | null = null;
let energyTracks: SearchResult[] = [];
let energyCovers: string[] = [];
let energyHero: string | null = null;
let globalTracks: SearchResult[] = [];
let globalCovers: string[] = [];
let globalHero: string | null = null;
let dailyReplayTracks: SearchResult[] = [];
let dailyReplayCovers: string[] = [];
let dailyReplayHero: string | null = null;
let dailyNightTracks: SearchResult[] = [];
let dailyNightCovers: string[] = [];
let dailyNightHero: string | null = null;

if (plan && plan.mixes.length >= 7) {
  const p = plan.mixes;
  todayTracks = p[0].tracks; todayCovers = p[0].mosaicCovers; todayHero = p[0].heroCover;
  freshTracks = p[1].tracks; freshCovers = p[1].mosaicCovers; freshHero = p[1].heroCover;
  chillTracks = p[2].tracks; chillCovers = p[2].mosaicCovers; chillHero = p[2].heroCover;
  energyTracks = p[3].tracks; energyCovers = p[3].mosaicCovers; energyHero = p[3].heroCover;
  globalTracks = p[4].tracks; globalCovers = p[4].mosaicCovers; globalHero = p[4].heroCover;
  dailyReplayTracks = p[5].tracks; dailyReplayCovers = p[5].mosaicCovers; dailyReplayHero = p[5].heroCover;
  dailyNightTracks = p[6].tracks; dailyNightCovers = p[6].mosaicCovers; dailyNightHero = p[6].heroCover;
} else {

  // 01. Daily Mix 01 — Today's Blend
  todayTracks = dedupeResults(
    [
      ...seededShuffle([...pools.favResults, ...pools.tasteCurated], `daily:${dayKey}:01:primary`).slice(0, 8),
      ...seededShuffle(pools.allCuratedPool, `daily:${dayKey}:01:fill`),
    ],
    14
  );
  todayCovers = collectMosaicCovers(todayTracks);
  todayHero = pickDistinctHeroCover(todayTracks, usedHeroCovers, [recentArtists[0]?.avatar]);

  // 02. Daily Mix 02 — Daily Discovery
  freshTracks = dedupeResults(
    seededShuffle(pools.discoverySource, `daily:${dayKey}:02:discovery`),
    14
  );
  freshCovers = collectMosaicCovers(freshTracks);
  freshHero = pickDistinctHeroCover(freshTracks, usedHeroCovers, [recentArtists[1]?.avatar]);

  // 03. Daily Mix 03 — Daily Chill
  chillTracks = dedupeResults(
    [
      ...seededShuffle(pools.chillUserPool, `daily:${dayKey}:03:user`).slice(0, 5),
      ...seededShuffle(
        pools.chillCuratedPool.length > 0 ? pools.chillCuratedPool : pools.allCuratedPool,
        `daily:${dayKey}:03:pool`
      ),
    ],
    14
  );
  chillCovers = collectMosaicCovers(chillTracks);
  chillHero = pickDistinctHeroCover(chillTracks, usedHeroCovers, [recentArtists[2]?.avatar]);

  // 04. Daily Mix 04 — Daily Energy
  energyTracks = dedupeResults(
    [
      ...seededShuffle(pools.energyUserPool, `daily:${dayKey}:04:user`).slice(0, 5),
      ...seededShuffle(
        pools.energyCuratedPool.length > 0 ? pools.energyCuratedPool : pools.allCuratedPool,
        `daily:${dayKey}:04:pool`
      ),
    ],
    14
  );
  energyCovers = collectMosaicCovers(energyTracks);
  energyHero = pickDistinctHeroCover(energyTracks, usedHeroCovers, [recentArtists[3]?.avatar]);

  // 05. Daily Mix 05 — Daily Asia & Global
  const globalCats = ['vpop', 'kpop', 'jpop', 'usuk']
    .flatMap((c) => curatedByCategory?.[c] || []);
  const globalPool = globalCats.length >= 8 ? dedupeResults(globalCats, 60) : pools.allCuratedPool;
  globalTracks = dedupeResults(
    seededShuffle(globalPool, `daily:${dayKey}:05:global`),
    14
  );
  globalCovers = collectMosaicCovers(globalTracks);
  globalHero = pickDistinctHeroCover(globalTracks, usedHeroCovers, [recentArtists[4]?.avatar]);

  // 06. Daily Mix 06 — Daily Replay
  const dailyReplaySeeded = dedupeResults([...pools.replayRanked, ...pools.favResults], 14);
  dailyReplayTracks =
    dailyReplaySeeded.length >= 8
      ? dailyReplaySeeded
      : dedupeResults(
          [...dailyReplaySeeded, ...seededShuffle(pools.allCuratedPool, `daily:${dayKey}:06:replay`)],
          14
        );
  dailyReplayCovers = collectMosaicCovers(dailyReplayTracks);
  dailyReplayHero = pickDistinctHeroCover(dailyReplayTracks, usedHeroCovers, [recentArtists[5]?.avatar]);

  // 07. Daily Mix 07 — Late Night Drive
  const dailyNightCats = ['nightdrive', 'lofi', 'working', 'cortisol']
    .flatMap((c) => curatedByCategory?.[c] || [])
    .filter(isMusicOnlyMixItem);
  dailyNightTracks = dedupeResults(
    seededShuffle(
      dailyNightCats.length >= 8 ? dailyNightCats : pools.allCuratedPool,
      `daily:${dayKey}:07:night`
    ),
    14
  );
  dailyNightCovers = collectMosaicCovers(dailyNightTracks);
  dailyNightHero = pickDistinctHeroCover(dailyNightTracks, usedHeroCovers, [recentArtists[6]?.avatar]);
}

  const artistHighlight = pools.artistHighlight;

  return [
    {
      id: `daily_mix_01_${dayKey}`,
      mixNumber: '01',
      artist: 'Daily Mix 01',
      title: pickWeeklyText(
        language,
        'Daily Mix 01 — Giai điệu hôm nay',
        "Daily Mix 01 — Today's Blend",
        'Daily Mix 01 — 今日のブレンド',
        'Daily Mix 01 — 今日主打',
        'Daily Mix 01 — 오늘의 블렌드'
      ),
      description: artistHighlight
        ? pickWeeklyText(
            language,
            `Danh sách phát trong ngày xoay quanh ${artistHighlight} và các nghệ sĩ bạn nghe`,
            `Daily blend tuned around ${artistHighlight}`,
            `${artistHighlight} やよく聴くアーティストに合わせた今日のミックス`,
            `围绕 ${artistHighlight} 与你常听艺人调制的今日混音`,
            `${artistHighlight} 및 자주 듣는 아티스트 중심의 오늘 믹스`
          )
        : pickWeeklyText(
            language,
            'Danh sách trộn bài cá nhân hóa làm mới mỗi ngày lúc 00:00',
            'Personalized daily mix refreshed every midnight',
            '毎日00:00に更新されるパーソナライズ・デイリーミックス',
            '每天 00:00 自动刷新的个性化每日混音',
            '매일 자정(00:00)에 새로고침되는 맞춤형 데일리 믹스'
          ),
      subtitle: pickWeeklyText(
        language,
        'Giai điệu hôm nay',
        "Today's Blend",
        '今日のブレンド',
        '今日精选混音',
        '오늘의 추천 믹스'
      ),
      artistsCaption: formatArtistsCaption(todayTracks, language),
      badge: 'DAILY MIX 01',
      weekLabel: dayLabel,
      accentHex: '#00e5ff',
      cover_art: todayHero || todayCovers[0] || recentArtists[0]?.avatar || null,
      heroCover: todayHero,
      mosaicCovers: todayCovers,
      track_count: todayTracks.length,
      tracks: todayTracks,
    },
    {
      id: `daily_mix_02_${dayKey}`,
      mixNumber: '02',
      artist: 'Daily Mix 02',
      title: pickWeeklyText(
        language,
        'Daily Mix 02 — Khám phá trong ngày',
        'Daily Mix 02 — Daily Discovery',
        'Daily Mix 02 — 今日のディスカバリー',
        'Daily Mix 02 — 今日新发现',
        'Daily Mix 02 — 오늘의 발견'
      ),
      description: pickWeeklyText(
        language,
        'Những bản nhạc mới mẻ được chọn lọc riêng cho hôm nay',
        'Fresh tracks curated specifically for today',
        '今日のために厳選された新しいサウンド',
        '专为今天挑选的新鲜曲目',
        '오늘을 위해 특별히 엄선한 새로운 트랙'
      ),
      subtitle: pickWeeklyText(
        language,
        'Khám phá trong ngày',
        'Daily Discovery',
        'デイリーディスカバリー',
        '每日新发现',
        '데일리 디스커버리'
      ),
      artistsCaption: formatArtistsCaption(freshTracks, language),
      badge: 'DAILY MIX 02',
      weekLabel: dayLabel,
      accentHex: '#ff6b9d',
      cover_art: freshHero || freshCovers[0] || null,
      heroCover: freshHero,
      mosaicCovers: freshCovers,
      track_count: freshTracks.length,
      tracks: freshTracks,
    },
    {
      id: `daily_mix_03_${dayKey}`,
      mixNumber: '03',
      artist: 'Daily Mix 03',
      title: pickWeeklyText(
        language,
        'Daily Mix 03 — Chill & Thư giãn',
        'Daily Mix 03 — Daily Chill',
        'Daily Mix 03 — デイリーチル',
        'Daily Mix 03 — 每日轻舒',
        'Daily Mix 03 — 데일리 칠'
      ),
      description: pickWeeklyText(
        language,
        'Giai điệu êm dịu, Lo-Fi và Acoustic cho một ngày nhẹ nhàng',
        'Smooth Lo-Fi, Acoustic, and relaxing chill beats for today',
        '穏やかな一日のためのLo-Fi＆アコースティックチル',
        '伴你度过轻松一天的 Lo-Fi、原声与轻柔节拍',
        '편안한 하루를 위한 부드러운 Lo-Fi 및 어쿠스틱 비트'
      ),
      subtitle: pickWeeklyText(
        language,
        'Chill & Thư giãn',
        'Daily Chill',
        'デイリーチル',
        '每日舒缓',
        '데일리 칠'
      ),
      artistsCaption: formatArtistsCaption(chillTracks, language),
      badge: 'DAILY MIX 03',
      weekLabel: dayLabel,
      accentHex: '#5eead4',
      cover_art: chillHero || chillCovers[0] || null,
      heroCover: chillHero,
      mosaicCovers: chillCovers,
      track_count: chillTracks.length,
      tracks: chillTracks,
    },
    {
      id: `daily_mix_04_${dayKey}`,
      mixNumber: '04',
      artist: 'Daily Mix 04',
      title: pickWeeklyText(
        language,
        'Daily Mix 04 — Bùng nổ năng lượng',
        'Daily Mix 04 — Daily Energy',
        'Daily Mix 04 — デイリーエナジー',
        'Daily Mix 04 — 每日元气',
        'Daily Mix 04 — 데일리 에너지'
      ),
      description: pickWeeklyText(
        language,
        'EDM, Hip-Hop và nhịp điệu khuấy động năng lượng suốt cả ngày',
        'High-energy EDM, Hip-Hop, and workout rhythms',
        '一日を盛り上げるEDM・ヒップホップ＆ワークアウトビート',
        '为你全天注入活力的 EDM、嘻哈与运动节拍',
        '하루 종일 에너지를 채우는 EDM, 힙합 및 운동 리듬'
      ),
      subtitle: pickWeeklyText(
        language,
        'Bùng nổ năng lượng',
        'Daily Energy',
        'デイリーエナジー',
        '每日能量',
        '데일리 에너지'
      ),
      artistsCaption: formatArtistsCaption(energyTracks, language),
      badge: 'DAILY MIX 04',
      weekLabel: dayLabel,
      accentHex: '#facc15',
      cover_art: energyHero || energyCovers[0] || null,
      heroCover: energyHero,
      mosaicCovers: energyCovers,
      track_count: energyTracks.length,
      tracks: energyTracks,
    },
    {
      id: `daily_mix_05_${dayKey}`,
      mixNumber: '05',
      artist: 'Daily Mix 05',
      title: pickWeeklyText(
        language,
        'Daily Mix 05 — Tuyển chọn Á - Âu',
        'Daily Mix 05 — Daily Global',
        'Daily Mix 05 — デイリーグローバル',
        'Daily Mix 05 — 每日亚欧美精选',
        'Daily Mix 05 — 데일리 글로벌'
      ),
      description: pickWeeklyText(
        language,
        'Sự giao thoa giữa V-Pop, K-Pop, J-Pop và các bản hit US/UK',
        'Cross-genre mix uniting V-Pop, K-Pop, J-Pop, and US/UK hits',
        'V-Pop・K-Pop・J-PopとUS/UKヒットが交差するグローバル選曲',
        '融合 V-Pop、K-Pop、J-Pop 与欧美热门的跨界混音',
        'V-Pop, K-Pop, J-Pop과 US/UK 히트곡이 어우러진 믹스'
      ),
      subtitle: pickWeeklyText(
        language,
        'Tuyển chọn Á - Âu',
        'Daily Global',
        'デイリーグローバル',
        '每日全球汇',
        '데일리 글로벌'
      ),
      artistsCaption: formatArtistsCaption(globalTracks, language),
      badge: 'DAILY MIX 05',
      weekLabel: dayLabel,
      accentHex: '#c084fc',
      cover_art: globalHero || globalCovers[0] || null,
      heroCover: globalHero,
      mosaicCovers: globalCovers,
      track_count: globalTracks.length,
      tracks: globalTracks,
    },
    {
      id: `daily_mix_06_${dayKey}`,
      mixNumber: '06',
      artist: 'Daily Mix 06',
      title: pickWeeklyText(
        language,
        'Daily Mix 06 — Nghe lại cực cuốn',
        'Daily Mix 06 — Daily Replay',
        'Daily Mix 06 — デイリーリプレイ',
        'Daily Mix 06 — 每日循环',
        'Daily Mix 06 — 데일리 리플레이'
      ),
      description: pickWeeklyText(
        language,
        'Những giai điệu quen thuộc bạn nghe nhiều nhất và yêu thích gần đây',
        'Your most-replayed favorites blended fresh for today',
        'よく聴くお気に入り曲を中心にまとめた今日のミックス',
        '精选你近期最常循环与红心收藏的曲目',
        '최근 자주 들은 애청곡을 오늘에 맞게 엮었어요'
      ),
      subtitle: pickWeeklyText(
        language,
        'Nghe lại yêu thích',
        'Daily Replay',
        'デイリーリプレイ',
        '每日循环',
        '데일리 리플레이'
      ),
      artistsCaption: formatArtistsCaption(dailyReplayTracks, language),
      badge: 'DAILY MIX 06',
      weekLabel: dayLabel,
      accentHex: '#fb923c',
      cover_art: dailyReplayHero || dailyReplayCovers[0] || null,
      heroCover: dailyReplayHero,
      mosaicCovers: dailyReplayCovers,
      track_count: dailyReplayTracks.length,
      tracks: dailyReplayTracks,
    },
    {
      id: `daily_mix_07_${dayKey}`,
      mixNumber: '07',
      artist: 'Daily Mix 07',
      title: pickWeeklyText(
        language,
        'Daily Mix 07 — Lái xe đêm',
        'Daily Mix 07 — Late Night Drive',
        'Daily Mix 07 — レイトナイト・ドライブ',
        'Daily Mix 07 — 深夜兜风',
        'Daily Mix 07 — 심야 드라이브'
      ),
      description: pickWeeklyText(
        language,
        'Giai điệu êm ái, synth và nhịp chill cho những chuyến đi đêm',
        'Atmospheric synth and mellow midnight beats for late night rides',
        '夜のドライブにぴったりな心地よいシンセ＆チルビート',
        '适合深夜出行与放空的迷人合成器与舒缓节拍',
        '밤 드라이브에 어울리는 몽환적이고 부드러운 심야 비트'
      ),
      subtitle: pickWeeklyText(
        language,
        'Lái xe đêm',
        'Late Night Drive',
        'レイトナイト',
        '深夜兜风',
        '심야 드라이브'
      ),
      artistsCaption: formatArtistsCaption(dailyNightTracks, language),
      badge: 'DAILY MIX 07',
      weekLabel: dayLabel,
      accentHex: '#a3e635',
      cover_art: dailyNightHero || dailyNightCovers[0] || null,
      heroCover: dailyNightHero,
      mosaicCovers: dailyNightCovers,
      track_count: dailyNightTracks.length,
      tracks: dailyNightTracks,
    },
  ];
}

/**
 * Rust-backed deterministic shuffle (same FNV-1a + LCG as `seededShuffle`).
 * Async so the sync mix builders can opt in later; falls back to JS off-Tauri.
 */
export async function seededShuffleNative<T>(items: readonly T[], seedInput: string): Promise<T[]> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return seededShuffle(items, seedInput);
  try {
    return await invoke<T[]>('seeded_shuffle', { items, seed: seedInput });
  } catch {
    return seededShuffle(items, seedInput);
  }
}
