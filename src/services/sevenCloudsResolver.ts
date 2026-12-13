import { invoke } from '@tauri-apps/api/core';
import { extractCleanYtId } from '../utils/trackUtils';
import { getApiAuthToken, getClientAttestationHeaders, resolveApiEndpoint, DEFAULT_API_ORIGIN } from './apiAuth';

// In-memory cache for resolved 7clouds video IDs: key = `${title}___${artist}`.toLowerCase()
const sevenCloudsCache = new Map<string, string>();
// In-memory cache for unblocked alternative video IDs (Topic / 7clouds / Lyric channels)
const unblockedAudioCache = new Map<string, string>();

/**
 * Clears in-memory and sessionStorage cache of unblocked video alternatives.
 */
export function clearUnblockedAudioCache(): void {
  unblockedAudioCache.clear();
  sevenCloudsCache.clear();
  try {
    if (typeof sessionStorage !== 'undefined') {
      for (let i = sessionStorage.length - 1; i >= 0; i--) {
        const key = sessionStorage.key(i);
        if (key && (key.startsWith('spytify_unblocked_') || key.startsWith('spytify_7c_'))) {
          sessionStorage.removeItem(key);
        }
      }
    }
  } catch {}
}

// Automatically clear corrupted cache from previous sessions on startup
clearUnblockedAudioCache();

/**
 * Known high-quality lyric and audio channels on YouTube that do not block embedding
 * and do not include movie/MV intro/outro dialogues.
 */
const KNOWN_LYRIC_CHANNELS = [
  '7clouds',
  '7clouds rap',
  '7clouds country',
  '7clouds indie',
  '7clouds dance',
  'taz network',
  'shadow music',
  'cassiopeia',
  'lyrical lemonade',
  'vibe music',
  'unique vibes',
  'sensual musique',
  'chill nation',
  'trap nation',
  'rap nation',
  'house nation',
  'indie nation',
  'wavemusic',
  'proximity',
  'syrebralvibes',
  'superblyrics',
  'the vibe guide',
  'dan music',
  'mistletoe',
  'marvele',
];

/**
 * Normalizes title & artist by removing bracketed info, feat tags, etc.
 */
export function cleanQueryTerm(text: string): string {
  if (!text) return '';
  return text
    .replace(/\([^)]*\)|\[[^\]]*\]/g, ' ')
    .replace(/\b(?:feat|ft|cùng với|với|official\s*music\s*video|official\s*video|mv|audio|lyrics?)\b/gi, ' ')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Checks if author matches an official YouTube Music Topic channel.
 * (e.g. "Juice WRLD - Topic", "The Weeknd - Topic")
 * Topic audio streams have clean studio sound and are embed-enabled worldwide.
 */
export function isTopicChannel(author?: string): boolean {
  if (!author) return false;
  const a = author.trim().toLowerCase();
  return a.endsWith('- topic') || a.endsWith(' topic') || a.includes(' - topic') || a === 'topic';
}

/**
 * Checks if author or title matches 7clouds or 7clouds rap
 */
export function is7CloudsMatch(item: { author?: string; title?: string }): boolean {
  const author = (item.author || '').toLowerCase();
  const title = (item.title || '').toLowerCase();
  return (
    author.includes('7cloud') ||
    author.includes('7 cloud') ||
    title.includes('7cloud') ||
    title.includes('7 cloud') ||
    author.includes('7clouds rap') ||
    title.includes('7clouds rap')
  );
}

/**
 * Checks if author or title matches any known lyric / audio channel
 */
export function isLyricChannelMatch(author?: string, title?: string): boolean {
  const a = (author || '').toLowerCase();
  const t = (title || '').toLowerCase();
  if (is7CloudsMatch({ author, title })) return true;
  if (isTopicChannel(author)) return true;
  if (KNOWN_LYRIC_CHANNELS.some(c => a.includes(c) || t.includes(c))) return true;
  if (t.includes('(lyrics)') || t.includes('[lyrics]') || t.includes('(lyric video)') || t.includes('[lyric video]')) return true;
  return false;
}

/**
 * Strictly verifies that a candidate video is actually the intended song
 * and NOT an unrelated song (such as a trending recommendation, unrelated artist or ad).
 */
const hasCjk = (s: string): boolean => /[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/u.test(s);
const tokenizeMatch = (s: string): string[] => s.toLowerCase().match(/[\p{L}\p{N}]+/gu) || [];

/**
 * Native (Rust) batch variant of the `isSongRelevantMatch` filter: sends the
 * whole candidate list to the Rust core once instead of running regex/Set
 * work per item on the JS thread. Falls back to the JS filter on the web build.
 */
export async function filterRelevantCandidatesNative<T extends { title?: string; author?: string }>(
  candidates: T[],
  targetTitle: string,
  targetArtist: string
): Promise<T[]> {
  if (!candidates || candidates.length === 0) return [];
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) {
    return candidates.filter(c => isSongRelevantMatch(c, targetTitle, targetArtist));
  }
  try {
    return await invoke<T[]>('filter_relevant_candidates', {
      candidates,
      targetTitle,
      targetArtist,
    });
  } catch {
    return candidates.filter(c => isSongRelevantMatch(c, targetTitle, targetArtist));
  }
}

export function isSongRelevantMatch(
  candidate: { title?: string; author?: string },
  targetTitle: string,
  targetArtist: string
): boolean {
  if (!candidate || !targetTitle) return false;
  const cTitleLower = (candidate.title || '').toLowerCase();
  const cAuthorLower = (candidate.author || '').toLowerCase();
  const targetTitleLower = targetTitle.toLowerCase();

  // Từ chối bản remix/speed-up/cover/reaction/karaoke trừ khi bài gốc cũng có từ khóa đó
  const unwantedVariants = ['nightcore', 'slowed', '8d', 'karaoke', 'instrumental', 'cover', 'reaction', 'parody'];
  if (unwantedVariants.some(tag => cTitleLower.includes(tag) && !targetTitleLower.includes(tag))) {
    return false;
  }

  // 1. Kiểm tra khớp tên bài hát theo từng từ hoàn chỉnh (tránh "apt" khớp "chapter"/"rapture")
  const cleanedT = cleanQueryTerm(targetTitle);
  let tWords = tokenizeMatch(cleanedT).filter(w => w.length >= 2 || hasCjk(w));
  if (tWords.length === 0) {
    tWords = tokenizeMatch(targetTitle).filter(w => w.length >= 1);
  }
  if (tWords.length === 0) return false;

  const cTitleTokens = new Set(tokenizeMatch(candidate.title || ''));
  const matchedTitleCount = tWords.filter(w =>
    hasCjk(w) ? cTitleLower.includes(w) : cTitleTokens.has(w)
  ).length;
  const requiredTitleCount = tWords.length <= 2 ? tWords.length : Math.ceil(tWords.length * 0.65);
  if (matchedTitleCount < requiredTitleCount) {
    return false;
  }

  // 2. Kiểm tra khớp nghệ sĩ khi biết tên nghệ sĩ (tránh bài trùng tên như "Taste", "Animals", "Stay")
  const genericArtists = new Set([
    'youtube',
    'unknown',
    'unknown artist',
    'various artists',
    'topic',
    'soundcloud',
    'audius',
  ]);
  const rawArtistLower = (targetArtist || '').trim().toLowerCase();
  if (rawArtistLower && !genericArtists.has(rawArtistLower)) {
    const aWords = tokenizeMatch(cleanQueryTerm(targetArtist)).filter(w => w.length >= 2 || hasCjk(w));
    if (aWords.length > 0) {
      const cAllTokens = new Set([...cTitleTokens, ...tokenizeMatch(candidate.author || '')]);
      const cAllLower = `${cTitleLower} ${cAuthorLower}`;
      const matchedArtist = aWords.some(w =>
        hasCjk(w) ? cAllLower.includes(w) : cAllTokens.has(w)
      );
      if (!matchedArtist) {
        return false;
      }
    }
  }

  return true;
}

/**
 * Helper to query high-speed YouTube search API
 * Uses native Rust command in Tauri desktop, or high-speed Vercel Edge API on Web/PWA.
 */
async function queryYtSearch(query: string): Promise<Array<{ videoId: string; title: string; author: string }>> {
  // 1. In Tauri desktop app: call native Rust backend directly (0ms latency, zero CORS, no 404s)
  if (typeof window !== 'undefined' && (window as any).__TAURI_INTERNALS__) {
    try {
      const results = await invoke<Array<{
        url_or_id: string;
        title: string;
        artist: string;
      }>>('search_online', { query, source: 'youtube' });
      if (results && results.length > 0) {
        return results.map(r => ({
          videoId: extractCleanYtId(r.url_or_id) || r.url_or_id,
          title: r.title,
          author: r.artist,
        }));
      }
    } catch (e) {
      console.warn('[queryYtSearch] Tauri native search error, using web fallback:', e);
    }
  }

  // 2. Web / PWA fallback
  try {
    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 8500);
    const origin = typeof window !== 'undefined' && window.location ? window.location.origin : '';
    const [token, attestHeaders] = await Promise.all([
      getApiAuthToken().catch(() => null),
      getClientAttestationHeaders('GET', '/api/yt-search').catch(() => ({})),
    ]);
    const reqHeaders: Record<string, string> = {
      ...attestHeaders,
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    };

    let res: Response | null = null;
    // If running on custom domain or Vercel domain, try local relative /api/yt-search
    if (
      typeof window !== 'undefined' &&
      (window.location.hostname.includes('spytify.stream') || window.location.hostname.includes('vercel.app'))
    ) {
      try {
        const test = await fetch(`/api/yt-search?q=${encodeURIComponent(query)}`, {
          headers: reqHeaders,
          signal: controller.signal,
        });
        if (test.ok) res = test;
      } catch {}
    }

    // Otherwise use canonical/configured API endpoint (skip duplicate hit if already on canonical origin)
    const fallbackUrl = resolveApiEndpoint(undefined, '/api/yt-search', `${DEFAULT_API_ORIGIN}/api/yt-search`);
    if ((!res || !res.ok) && (fallbackUrl.startsWith('http') || origin !== 'https://www.spytify.stream')) {
      res = await fetch(
        `${fallbackUrl}?q=${encodeURIComponent(query)}`,
        { headers: reqHeaders, signal: controller.signal }
      );
    }
    clearTimeout(timeoutId);

    if (res && res.ok) {
      const data = await res.json();
      return (data?.items || []) as Array<{ videoId: string; title: string; author: string }>;
    }
  } catch {}
  return [];
}

/**
 * Synchronously retrieves a cached unblocked alternative video ID if available in memory or sessionStorage.
 */
const SONTUNG_SAMPLE_IDS = new Set(['abPmZCZZrFA', 'cp8ec_4vh_c', 'FN7ALfpGxiI', 'Llw9Q6akRo4', 'knW7-x7Y7RE', '6t-MjBazs3o', 'xypzmu5mMPY', 'psZ1g9fMfeo']);

export function setCachedUnblockedVideoId(title: string, artist: string, videoId: string): void {
  if (!title || !videoId) return;
  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return;
  const cleanVid = extractCleanYtId(videoId) || videoId.trim();
  if (!cleanVid) return;
  const unblockKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  unblockedAudioCache.set(unblockKey, cleanVid);
  try {
    if (typeof sessionStorage !== 'undefined') {
      sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, cleanVid);
    }
  } catch {}
}

export function evictUnblockedAudioCache(title: string, artist: string, badVideoId?: string): void {
  if (!title) return;
  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return;
  const cleanBad = badVideoId ? (extractCleanYtId(badVideoId) || badVideoId.trim()) : '';
  const unblockKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  const current = unblockedAudioCache.get(unblockKey);
  if (!cleanBad || current === cleanBad) {
    unblockedAudioCache.delete(unblockKey);
  }
  try {
    if (typeof sessionStorage !== 'undefined') {
      const stored = sessionStorage.getItem(`spytify_unblocked_${unblockKey}`);
      if (stored && (!cleanBad || stored === cleanBad)) {
        sessionStorage.removeItem(`spytify_unblocked_${unblockKey}`);
      }
    }
  } catch {}
}

export function getCachedUnblockedVideoId(
  title: string,
  artist: string,
  blockedId?: string,
  excludedVideoIds?: Iterable<string>
): string | null {
  if (!title) return null;
  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return null;
  const excluded = new Set<string>();
  const cleanBlocked = blockedId ? (extractCleanYtId(blockedId) || blockedId.trim()) : '';
  if (cleanBlocked) excluded.add(cleanBlocked);
  if (excludedVideoIds) {
    for (const id of excludedVideoIds) {
      const cleanId = extractCleanYtId(id) || id.trim();
      if (cleanId) excluded.add(cleanId);
    }
  }
  const isSonTung = cleanA.includes('sơn tùng') || cleanA.includes('son tung') || cleanA.includes('m-tp');
  const unblockKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  if (unblockedAudioCache.has(unblockKey)) {
    const hit = unblockedAudioCache.get(unblockKey)!;
    if (!isSonTung && SONTUNG_SAMPLE_IDS.has(hit)) {
      unblockedAudioCache.delete(unblockKey);
    } else if (hit && !excluded.has(hit)) {
      return hit;
    }
  }
  try {
    if (typeof sessionStorage !== 'undefined') {
      const stored = sessionStorage.getItem(`spytify_unblocked_${unblockKey}`);
      if (stored) {
        if (!isSonTung && SONTUNG_SAMPLE_IDS.has(stored)) {
          sessionStorage.removeItem(`spytify_unblocked_${unblockKey}`);
        } else if (!excluded.has(stored)) {
          unblockedAudioCache.set(unblockKey, stored);
          return stored;
        }
      }
    }
  } catch {}
  return null;
}

/**
 * Synchronously retrieves a cached 7clouds video ID if available in memory or sessionStorage.
 * This guarantees 0ms lookup without breaking user gesture / mobile autoplay.
 */
export function getCached7CloudsVideoId(title: string, artist: string): string | null {
  if (!title) return null;
  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return null;
  const isSonTung = cleanA.includes('sơn tùng') || cleanA.includes('son tung') || cleanA.includes('m-tp');
  const cacheKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  if (sevenCloudsCache.has(cacheKey)) {
    const hit = sevenCloudsCache.get(cacheKey)!;
    if (!isSonTung && SONTUNG_SAMPLE_IDS.has(hit)) {
      sevenCloudsCache.delete(cacheKey);
    } else {
      return hit;
    }
  }
  try {
    if (typeof sessionStorage !== 'undefined') {
      const stored = sessionStorage.getItem(`spytify_7c_${cacheKey}`);
      if (stored) {
        if (!isSonTung && SONTUNG_SAMPLE_IDS.has(stored)) {
          sessionStorage.removeItem(`spytify_7c_${cacheKey}`);
        } else {
          sevenCloudsCache.set(cacheKey, stored);
          return stored;
        }
      }
    }
  } catch {}
  return null;
}

/**
 * Resolves a YouTube track to its 7clouds / 7clouds rap version if available.
 * If found, returns the 7clouds video ID (providing clean playback without intro/outro pauses).
 * If not found, falls back to the original video ID.
 */
export async function resolve7CloudsVideoId(
  title: string,
  artist: string,
  fallbackVideoId: string
): Promise<string> {
  const cleanFallback = extractCleanYtId(fallbackVideoId) || fallbackVideoId.trim();
  if (!title || title.trim().length === 0) return cleanFallback;

  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return cleanFallback;

  const cacheKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  if (sevenCloudsCache.has(cacheKey)) {
    return sevenCloudsCache.get(cacheKey)!;
  }

  // Also check sessionStorage if available
  try {
    if (typeof sessionStorage !== 'undefined') {
      const stored = sessionStorage.getItem(`spytify_7c_${cacheKey}`);
      if (stored) {
        sevenCloudsCache.set(cacheKey, stored);
        return stored;
      }
    }
  } catch {}

  const query = `${cleanT} ${cleanA} 7clouds rap`.trim();
  const items = await queryYtSearch(query);

  // 1. First priority: exact 7clouds Rap or 7clouds channel that matches the song
  const sevenCloudsItem = items.find(
    i => is7CloudsMatch(i) && isSongRelevantMatch(i, title, artist) && i.videoId
  );

  if (sevenCloudsItem?.videoId) {
    const foundVid = extractCleanYtId(sevenCloudsItem.videoId) || sevenCloudsItem.videoId;
    sevenCloudsCache.set(cacheKey, foundVid);
    try {
      if (typeof sessionStorage !== 'undefined') {
        sessionStorage.setItem(`spytify_7c_${cacheKey}`, foundVid);
      }
    } catch {}
    return foundVid;
  }

  // Not found on 7clouds: return fallback (do not cache fallback to allow unblocked resolution)
  return cleanFallback;
}

/**
 * Resolves an unblocked alternative video when a YouTube song is embed-restricted (code 101/150)
 * or unavailable. Searches in order of priority:
 * 1. Official YouTube Music Topic Channel ("Artist - Topic")
 * 2. 7clouds / 7clouds Rap
 * 3. Similar Lyric Channels (Taz Network, Shadow Music, Cassiopeia, Vibe Music, etc.)
 */
export async function resolveUnblockedAudioVideoId(
  title: string,
  artist: string,
  blockedVideoId?: string,
  candidateVideos?: Array<{ videoId: string; title: string; author?: string }>,
  excludedVideoIds?: Iterable<string>
): Promise<string | null> {
  const cleanBlocked = blockedVideoId ? (extractCleanYtId(blockedVideoId) || blockedVideoId.trim()) : '';
  if (!title || title.trim().length === 0) return null;

  const excluded = new Set<string>();
  if (cleanBlocked) excluded.add(cleanBlocked);
  if (excludedVideoIds) {
    for (const id of excludedVideoIds) {
      const cleanId = extractCleanYtId(id) || id.trim();
      if (cleanId) excluded.add(cleanId);
    }
  }

  const cleanT = cleanQueryTerm(title);
  const cleanA = cleanQueryTerm(artist);
  if (!cleanT) return null;

  const unblockKey = `${cleanT.toLowerCase()}___${cleanA.toLowerCase()}`;
  if (unblockedAudioCache.has(unblockKey)) {
    const hit = unblockedAudioCache.get(unblockKey)!;
    if (hit && !excluded.has(hit)) return hit;
  }
  try {
    if (typeof sessionStorage !== 'undefined') {
      const stored = sessionStorage.getItem(`spytify_unblocked_${unblockKey}`);
      if (stored && !excluded.has(stored)) {
        unblockedAudioCache.set(unblockKey, stored);
        return stored;
      }
    }
  } catch {}

  // 0. Instant candidate evaluation from active search / playlist pool (strictly song relevant)
  if (candidateVideos && candidateVideos.length > 0) {
    const poolHit = candidateVideos.find(i => {
      const vid = extractCleanYtId(i.videoId) || i.videoId;
      if (!vid || excluded.has(vid)) return false;
      if (!isSongRelevantMatch(i, title, artist)) return false;
      const author = (i.author || '').toLowerCase();
      const t = (i.title || '').toLowerCase();
      return isTopicChannel(author) || is7CloudsMatch(i) || isLyricChannelMatch(author, t) || t.includes('official audio') || t.includes('audio');
    }) || candidateVideos.find(i => {
      const vid = extractCleanYtId(i.videoId) || i.videoId;
      return Boolean(vid && !excluded.has(vid) && isSongRelevantMatch(i, title, artist));
    });

    if (poolHit?.videoId) {
      const found = extractCleanYtId(poolHit.videoId) || poolHit.videoId;
      unblockedAudioCache.set(unblockKey, found);
      try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
      return found;
    }
  }

  // 1. First priority: YouTube Music Topic channel / Official Audio (Unblocked studio audio, no intro/outro delays)
  const topicItems = await queryYtSearch(`${cleanT} ${cleanA} topic`);
  const topicRelevant = await filterRelevantCandidatesNative(topicItems, title, artist);
  const topicHit = topicRelevant.find(i => {
    const vid = extractCleanYtId(i.videoId) || i.videoId;
    if (!vid || excluded.has(vid)) return false;
    if (!isSongRelevantMatch(i, title, artist)) return false;
    const author = (i.author || '').toLowerCase();
    const t = (i.title || '').toLowerCase();
    return isTopicChannel(author) || t.includes('topic') || t.includes('official audio') || t.includes('audio');
  });
  if (topicHit?.videoId) {
    const found = extractCleanYtId(topicHit.videoId) || topicHit.videoId;
    unblockedAudioCache.set(unblockKey, found);
    try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
    return found;
  }

  // 2. Second priority: 7clouds Rap or 7clouds channel
  const sevenCloudsItems = await queryYtSearch(`${cleanT} ${cleanA} 7clouds rap`);
  const sevenCloudsRelevant = await filterRelevantCandidatesNative(sevenCloudsItems, title, artist);
  const sevenCloudsHit = sevenCloudsRelevant.find(i => {
    const vid = extractCleanYtId(i.videoId) || i.videoId;
    if (!vid || excluded.has(vid)) return false;
    if (!isSongRelevantMatch(i, title, artist)) return false;
    return is7CloudsMatch(i);
  });
  if (sevenCloudsHit?.videoId) {
    const found = extractCleanYtId(sevenCloudsHit.videoId) || sevenCloudsHit.videoId;
    unblockedAudioCache.set(unblockKey, found);
    try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
    return found;
  }

  // 3. Third priority: Known lyric channels (Taz Network, Shadow Music, Cassiopeia, Vibe Music, etc.)
  const lyricItems = await queryYtSearch(`${cleanT} ${cleanA} lyrics`);
  const recognizedLyricHit = lyricItems.find(i => {
    const vid = extractCleanYtId(i.videoId) || i.videoId;
    if (!vid || excluded.has(vid)) return false;
    if (!isSongRelevantMatch(i, title, artist)) return false;
    return isLyricChannelMatch(i.author, i.title);
  });
  if (recognizedLyricHit?.videoId) {
    const found = extractCleanYtId(recognizedLyricHit.videoId) || recognizedLyricHit.videoId;
    unblockedAudioCache.set(unblockKey, found);
    try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
    return found;
  }

  // 4. Any alternative video with "Lyrics", "Audio", "Visualizer" or "Topic" in the title that matches the song
  const anyAudioHit = [...topicItems, ...sevenCloudsItems, ...lyricItems].find(i => {
    const vid = extractCleanYtId(i.videoId) || i.videoId;
    if (!vid || excluded.has(vid)) return false;
    if (!isSongRelevantMatch(i, title, artist)) return false;
    const t = (i.title || '').toLowerCase();
    return t.includes('lyric') || t.includes('audio') || t.includes('topic') || t.includes('visualizer');
  });
  if (anyAudioHit?.videoId) {
    const found = extractCleanYtId(anyAudioHit.videoId) || anyAudioHit.videoId;
    unblockedAudioCache.set(unblockKey, found);
    try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
    return found;
  }

  // 5. Ultimate Fallback: Any alternate upload of the song from search that matches the song
  const anyAlternateHit = [...topicItems, ...sevenCloudsItems, ...lyricItems].find(i => {
    const vid = extractCleanYtId(i.videoId) || i.videoId;
    return Boolean(vid && !excluded.has(vid) && isSongRelevantMatch(i, title, artist));
  });
  if (anyAlternateHit?.videoId) {
    const found = extractCleanYtId(anyAlternateHit.videoId) || anyAlternateHit.videoId;
    unblockedAudioCache.set(unblockKey, found);
    try { sessionStorage.setItem(`spytify_unblocked_${unblockKey}`, found); } catch {}
    return found;
  }

  return null;
}

/**
 * Cleans track metadata if the track came directly from a lyric/7clouds/topic video.
 * E.g. "Ellie Goulding - Hate Me (Lyrics) ft. Juice Wrld" ->
 * Title: "Hate Me", Artist: "Ellie Goulding, Juice WRLD"
 */
export function cleanTrackMetadata(rawTitle: string, rawArtist?: string): { title: string; artist: string } {
  let t = (rawTitle || '').trim();
  let a = (rawArtist || '').trim();

  // If author is "7clouds Rap", "7clouds", or "Topic", do not display channel name as artist!
  if (is7CloudsMatch({ author: a })) {
    a = '';
  }
  if (isTopicChannel(a)) {
    a = a.replace(/\s*-\s*topic$/i, '').replace(/\s+topic$/i, '').trim();
  }

  // Often titles are formatted as "Artist - Title [Lyrics] ft. Someone"
  if (t.includes(' - ')) {
    const parts = t.split(' - ');
    const possibleArtist = parts[0].trim();
    const possibleTitle = parts.slice(1).join(' - ').trim();

    if (!a || a.toLowerCase() === 'youtube' || a.toLowerCase() === 'various artists') {
      a = possibleArtist;
    }
    t = possibleTitle;
  }

  // Strip lyric / 7clouds tags from title
  t = t
    .replace(/\s*\((?:lyrics?|lyric\s*video|audio|official\s*audio|official\s*lyric\s*video|7clouds(?:\s*rap)?)\)/gi, '')
    .replace(/\s*\[(?:lyrics?|lyric\s*video|audio|official\s*audio|official\s*lyric\s*video|7clouds(?:\s*rap)?)\]/gi, '')
    .trim();

  return {
    title: t || rawTitle,
    artist: a || rawArtist || 'YouTube',
  };
}
