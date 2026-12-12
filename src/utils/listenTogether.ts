import { Track } from '../types';

export const LISTEN_TOGETHER_WEB_URL = 'https://www.spytify.stream/listen.html';
export const DOWNLOAD_SPYTIFY_URL = 'https://www.spytify.stream/#download';
export const SPYTIFY_DEEP_LINK_BASE = 'spytify://listen';

export type ListenTrackSource = 'youtube' | 'soundcloud' | 'audius' | 'local';

export interface ListenTogetherPayload {
  roomId: string | null;
  hostName: string | null;
  source: ListenTrackSource;
  trackId: string | null;
  title: string;
  artist: string;
  elapsedSecs: number;
  effectiveTimeSecs: number;
  isPlaying: boolean;
  sentAtSecs: number | null;
}

export interface DiscordRpcButton {
  label: string;
  url: string;
}

const SOURCE_TO_SHORT: Record<ListenTrackSource, string> = {
  youtube: 'yt',
  soundcloud: 'sc',
  audius: 'au',
  local: 'lc',
};

const SHORT_TO_SOURCE: Record<string, ListenTrackSource> = {
  yt: 'youtube',
  youtube: 'youtube',
  sc: 'soundcloud',
  soundcloud: 'soundcloud',
  au: 'audius',
  audius: 'audius',
  lc: 'local',
  local: 'local',
};

function clampStr(raw: string | null | undefined, maxLen: number): string {
  const clean = String(raw || '').trim();
  if (!clean) return '';
  return clean.length > maxLen ? clean.slice(0, maxLen) : clean;
}

function normalizeYoutubeId(raw: string): string {
  let v = String(raw || '').trim();
  if (v.startsWith('youtube_')) v = v.slice('youtube_'.length);
  if (v.startsWith('yt_')) v = v.slice('yt_'.length);
  const vMatch = v.match(/[?&]v=([A-Za-z0-9_-]{11})/);
  if (vMatch?.[1]) return vMatch[1];
  const shortMatch = v.match(/youtu\.be\/([A-Za-z0-9_-]{11})/);
  if (shortMatch?.[1]) return shortMatch[1];
  return v.slice(0, 64);
}

const SOUNDCLOUD_ALLOWED_HOSTS = new Set([
  'soundcloud.com',
  'www.soundcloud.com',
  'm.soundcloud.com',
  'on.soundcloud.com',
]);

export function sanitizeListenRoomId(raw: string | null | undefined): string | null {
  const clean = String(raw || '').trim();
  return /^spy_[A-Za-z0-9_-]{6,32}$/.test(clean) ? clean : null;
}

export function sanitizeListenTrackId(
  source: ListenTrackSource,
  raw: string | null | undefined
): string | null {
  const clean = String(raw || '').trim();
  if (!clean || clean.length > 256) return null;
  if (source === 'local') return null;

  if (source === 'youtube') {
    const normalized = normalizeYoutubeId(clean);
    return /^[A-Za-z0-9_-]{11}$/.test(normalized) ? normalized : null;
  }

  if (source === 'soundcloud') {
    try {
      const parsed = new URL(clean);
      if (parsed.protocol !== 'https:') return null;
      if (!SOUNDCLOUD_ALLOWED_HOSTS.has(parsed.hostname.toLowerCase())) return null;
      return parsed.toString();
    } catch {
      return null;
    }
  }

  if (source === 'audius') {
    if (/^[A-Za-z0-9_-]{1,64}$/.test(clean)) {
      return clean;
    }
    try {
      const parsed = new URL(clean);
      if (parsed.protocol !== 'https:') return null;
      const host = parsed.hostname.toLowerCase();
      if (host !== 'audius.co' && !host.endsWith('.audius.co')) return null;
      return parsed.toString();
    } catch {
      return null;
    }
  }

  return null;
}

export function sanitizeHttpsImageUrl(raw: string | null | undefined): string | null {
  const clean = String(raw || '').trim();
  if (!clean || clean.length > 512) return null;
  try {
    const parsed = new URL(clean);
    if (parsed.protocol !== 'https:') return null;
    const host = parsed.hostname.toLowerCase();
    if (!host || host === 'localhost' || host === '127.0.0.1' || host === '::1') return null;
    return parsed.toString();
  } catch {
    return null;
  }
}

function encodeParams(input: {
  roomId: string;
  hostName: string;
  shortSource: string;
  trackId: string;
  elapsedSecs: number;
  sentAtSecs: number;
  isPlaying: boolean;
  title: string;
  artist: string;
}): string {
  const params = new URLSearchParams();
  if (input.roomId) params.set('r', input.roomId);
  if (input.hostName) params.set('h', input.hostName);
  params.set('s', input.shortSource);
  if (input.trackId) params.set('id', input.trackId);
  params.set('t', String(input.elapsedSecs));
  params.set('ts', String(input.sentAtSecs));
  params.set('p', input.isPlaying ? '1' : '0');
  if (input.title) params.set('ti', input.title);
  if (input.artist) params.set('ar', input.artist);
  return params.toString();
}

export function buildListenTogetherUrl(options: {
  roomId?: string | null;
  hostName?: string | null;
  track: Pick<Track, 'id' | 'title' | 'artist' | 'source' | 'path_or_url'>;
  currentTimeSecs?: number;
  isPlaying?: boolean;
  nowMs?: number;
}): string {
  const source: ListenTrackSource =
    options.track.source === 'youtube' ||
    options.track.source === 'soundcloud' ||
    options.track.source === 'audius' ||
    options.track.source === 'local'
      ? options.track.source
      : options.track.source === 'catalog'
      ? 'local'
      : 'youtube';

  const shortSource = SOURCE_TO_SHORT[source];
  // Never expose local filesystem paths to external Discord button URLs
  let trackId = '';
  if (source === 'youtube') {
    trackId = normalizeYoutubeId(options.track.path_or_url || options.track.id || '');
  } else if (source === 'soundcloud' || source === 'audius') {
    trackId = clampStr(options.track.path_or_url || options.track.id || '', 220);
  }

  const elapsedSecs = Math.max(0, Math.floor(Number(options.currentTimeSecs) || 0));
  const sentAtSecs = Math.floor((options.nowMs ?? Date.now()) / 1000);
  const isPlaying = Boolean(options.isPlaying);
  const roomId = clampStr(options.roomId, 32);
  let hostName = clampStr(options.hostName, 24);
  let title = clampStr(options.track.title, 72);
  let artist = clampStr(options.track.artist, 40);

  let query = encodeParams({
    roomId,
    hostName,
    shortSource,
    trackId,
    elapsedSecs,
    sentAtSecs,
    isPlaying,
    title,
    artist,
  });

  if (LISTEN_TOGETHER_WEB_URL.length + 1 + query.length > 480) {
    title = clampStr(title, 36);
    artist = clampStr(artist, 24);
    hostName = clampStr(hostName, 16);
    query = encodeParams({
      roomId,
      hostName,
      shortSource,
      trackId: clampStr(trackId, 160),
      elapsedSecs,
      sentAtSecs,
      isPlaying,
      title,
      artist,
    });
  }

  return `${LISTEN_TOGETHER_WEB_URL}?${query}`.slice(0, 512);
}

export function buildSpytifyDeepLinkFromSearch(search: string): string {
  const cleanSearch = String(search || '').replace(/^\?/, '');
  return cleanSearch ? `${SPYTIFY_DEEP_LINK_BASE}?${cleanSearch}` : SPYTIFY_DEEP_LINK_BASE;
}

export function parseListenTogetherDeepLink(
  rawUrl: string,
  nowMs: number = Date.now()
): ListenTogetherPayload | null {
  const input = String(rawUrl || '').trim();
  if (!input || input.length > 1536) return null;

  let searchStr = '';
  const lower = input.toLowerCase();
  if (lower.startsWith('spytify://')) {
    const qIdx = input.indexOf('?');
    const withoutScheme = input.slice('spytify://'.length, qIdx >= 0 ? qIdx : undefined);
    const route = withoutScheme.replace(/\/+$/, '').toLowerCase();
    if (route && route !== 'listen' && route !== 'open') {
      return null;
    }
    searchStr = qIdx >= 0 ? input.slice(qIdx + 1) : '';
  } else {
    try {
      const parsed = new URL(input);
      if (parsed.protocol !== 'https:') return null;
      const host = parsed.hostname.toLowerCase();
      if (host !== 'www.spytify.stream' && host !== 'spytify.stream') return null;
      const path = parsed.pathname.toLowerCase();
      if (path !== '/listen.html' && path !== '/listen' && !path.startsWith('/app')) {
        return null;
      }
      searchStr = parsed.search.replace(/^\?/, '');
    } catch {
      return null;
    }
  }

  const params = new URLSearchParams(searchStr);
  const rawSource = (params.get('s') || '').trim().toLowerCase();
  const source: ListenTrackSource = SHORT_TO_SOURCE[rawSource] || 'youtube';
  const roomId = sanitizeListenRoomId(params.get('r'));
  const hostName = clampStr(params.get('h'), 48) || null;
  const trackId = sanitizeListenTrackId(source, params.get('id'));
  const title = clampStr(params.get('ti'), 120);
  const artist = clampStr(params.get('ar'), 80);

  if (!roomId && !trackId && !title) {
    return null;
  }

  const elapsedParsed = Number(params.get('t'));
  const elapsedSecs =
    Number.isFinite(elapsedParsed) && elapsedParsed >= 0 ? Math.floor(elapsedParsed) : 0;
  const sentAtParsed = Number(params.get('ts'));
  const sentAtSecs =
    Number.isFinite(sentAtParsed) && sentAtParsed > 0 ? Math.floor(sentAtParsed) : null;
  const isPlaying = params.get('p') !== '0';

  const nowSecs = Math.floor(nowMs / 1000);
  const driftSecs = sentAtSecs !== null ? nowSecs - sentAtSecs : 0;
  const effectiveTimeSecs =
    isPlaying && sentAtSecs !== null && driftSecs >= 0 && driftSecs <= 7200
      ? elapsedSecs + driftSecs
      : elapsedSecs;

  return {
    roomId,
    hostName,
    source,
    trackId,
    title,
    artist,
    elapsedSecs,
    effectiveTimeSecs,
    isPlaying,
    sentAtSecs,
  };
}

export function buildDiscordRpcButtons(listenUrl: string): DiscordRpcButton[] {
  const buttons: DiscordRpcButton[] = [];
  const safeListenUrl = String(listenUrl || '').trim();
  if (/^https?:\/\//i.test(safeListenUrl) && safeListenUrl.length <= 512) {
    buttons.push({
      label: 'Cùng nghe trên Spytify',
      url: safeListenUrl,
    });
  }
  buttons.push({
    label: 'Tải Spytify',
    url: DOWNLOAD_SPYTIFY_URL,
  });
  return buttons.slice(0, 2);
}
