import React, { useState, useEffect, useRef } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { Search, Loader2, Play, Music, Disc3, Sparkles, ArrowUpRight, ArrowLeft, X, History, FolderPlus, Check, ListMusic, ListPlus, ListStart } from 'lucide-react';
import { YoutubeIcon, SoundCloudIcon, AudiusIcon, SpyJamIcon, SpytifyBrandLogo } from './Icons';
import { SearchResult, Track } from '../types';
import { CatalogArtist, CatalogTrack, catalogTrackToTrack, getCatalogStreamUrl, getCatalogVideoUrl } from '../services/catalog';
import { getContrastTextColor, optimizeThumbnailUrl, handleImageError, sanitizeTrackTitle } from '../utils/trackUtils';
import { BROWSE_CATEGORIES, BrowseCategoryItem, getBrowseCategoryLabel } from '../utils/browseCategories';
import { isTrackLiveBroadcast } from '../utils/liveTrack';
import { SourceBadge } from './SourceBadge';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';

interface SearchViewProps {
  onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) => void;
  onSearchOnline: (query: string, source: string) => Promise<SearchResult[]>;
  localTracks: Track[];
  onTrackSelect: (track: Track) => void;
  currentTrack?: Track | null;
  accentColor?: string;
  language?: LanguageCode;
  initialQuery?: string;
  onQueryChange?: (query: string) => void;
  onAddToAlbum?: (track: Track) => void;
  onAddToQueue?: (track: Track) => void;
  onPlayNext?: (track: Track) => void;
  catalogTracks?: CatalogTrack[];
  catalogArtists?: CatalogArtist[];
  onPlayCatalogTrack?: (track: CatalogTrack) => void;
  onOpenCatalogArtist?: (artist: CatalogArtist) => void;
}

const POPULAR = ['Die With A Smile', 'APT. ROSÉ', 'Sơn Tùng M-TP', 'Creepy Nuts', 'Alan Walker', 'V-Pop 2025', 'Lo-Fi Beats', 'Billie Eilish'];

const getInitialSearchHistory = (): string[] => {
  try {
    const raw = localStorage.getItem('spytify_search_history');
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.filter((s): s is string => typeof s === 'string' && s.trim().length > 0);
      }
    }
  } catch {}
  return [];
};

const getInitialPlayedHistory = (): Array<{ title: string; artist: string }> => {
  try {
    const raw = localStorage.getItem('spytify_played_history');
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.filter(item => item && typeof item.title === 'string' && item.title.trim().length > 0);
      }
    }
  } catch {}
  return [];
};

const interleaveSearchResults = (items: SearchResult[], limit = 48): SearchResult[] => {
  const yt: SearchResult[] = [];
  const sc: SearchResult[] = [];
  const au: SearchResult[] = [];
  const other: SearchResult[] = [];

  for (const item of items) {
    if (item.source === 'youtube') yt.push(item);
    else if (item.source === 'soundcloud') sc.push(item);
    else if (item.source === 'audius') au.push(item);
    else other.push(item);
  }

  const mixed: SearchResult[] = [];
  let yi = 0;
  let si = 0;
  let ai = 0;
  let oi = 0;

  while (mixed.length < limit && (yi < yt.length || si < sc.length || ai < au.length || oi < other.length)) {
    for (let k = 0; k < 2 && yi < yt.length && mixed.length < limit; k++) {
      mixed.push(yt[yi++]);
    }
    if (si < sc.length && mixed.length < limit) {
      mixed.push(sc[si++]);
    }
    if (ai < au.length && mixed.length < limit) {
      mixed.push(au[ai++]);
    }
    if (oi < other.length && mixed.length < limit) {
      mixed.push(other[oi++]);
    }
  }

  return mixed;
};

type OnlineSource = 'youtube' | 'soundcloud' | 'audius';
const ALL_ONLINE_SOURCES: OnlineSource[] = ['youtube', 'soundcloud', 'audius'];

const getInitialEnabledOnlineSources = (): OnlineSource[] => {
  try {
    const raw = localStorage.getItem('spytify_search_enabled_sources');
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        const valid = parsed.filter((s): s is OnlineSource => ALL_ONLINE_SOURCES.includes(s));
        if (valid.length > 0) return valid;
      }
    }
  } catch {}
  return ALL_ONLINE_SOURCES;
};

const formatResultDuration = (secs?: number): string => {
  if (!secs || !isFinite(secs) || secs <= 0) return '';
  const m = Math.floor(secs / 60);
  const s = Math.floor(secs % 60);
  return `${m}:${s.toString().padStart(2, '0')}`;
};

type Filter = 'all' | 'youtube' | 'soundcloud' | 'audius' | 'spytify' | 'local';

export const SearchView: React.FC<SearchViewProps> = ({ 
  onPlaySearchResult, onSearchOnline, localTracks, onTrackSelect,
  currentTrack,
  accentColor = '#00E5FF',
  language = 'vi',
  initialQuery = '',
  onQueryChange,
  onAddToAlbum,
  onAddToQueue,
  onPlayNext,
  catalogTracks = [],
  catalogArtists = [],
  onPlayCatalogTrack,
  onOpenCatalogArtist,
}) => {
  const [queuedBadgeKey, setQueuedBadgeKey] = useState<string | null>(null);
  const queuedBadgeTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const flashQueuedBadge = (badgeKey: string) => {
    setQueuedBadgeKey(badgeKey);
    if (queuedBadgeTimerRef.current) clearTimeout(queuedBadgeTimerRef.current);
    queuedBadgeTimerRef.current = setTimeout(() => setQueuedBadgeKey(null), 1200);
  };

  const searchResultToTrack = (r: SearchResult): Track => ({
    id: r.url_or_id,
    title: r.title,
    artist: r.artist,
    album: r.album || 'Spytify Search',
    duration_secs: r.duration_secs || 210,
    path_or_url: r.url_or_id,
    cover_art: r.thumbnail,
    source: r.source || 'youtube',
    is_downloaded: false,
  });
  const [query, setQuery] = useState(initialQuery);
  const [filter, setFilter] = useState<Filter>('all');
  const [loading, setLoading] = useState(false);
  const [results, setResults] = useState<SearchResult[]>([]);
  const [suggestions, setSuggestions] = useState<string[]>([]);
  const [showSuggestions, setShowSuggestions] = useState(false);
  const [selectedIndex, setSelectedIndex] = useState<number>(-1);
  const [isTyping, setIsTyping] = useState(false);
  const [searchHistory, setSearchHistory] = useState<string[]>(getInitialSearchHistory);
  const [playedHistory, setPlayedHistory] = useState<Array<{ title: string; artist: string }>>(getInitialPlayedHistory);
  const [enabledOnlineSources, setEnabledOnlineSources] = useState<OnlineSource[]>(getInitialEnabledOnlineSources);
  const [activeBrowseCategory, setActiveBrowseCategory] = useState<BrowseCategoryItem | null>(null);

  const toggleOnlineSource = (src: OnlineSource) => {
    setEnabledOnlineSources(prev => {
      const exists = prev.includes(src);
      if (exists && prev.length <= 1) return prev;
      const next = exists ? prev.filter(s => s !== src) : [...prev, src];
      try {
        localStorage.setItem('spytify_search_enabled_sources', JSON.stringify(next));
      } catch {}
      return next;
    });
  };

  const searchContainerRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const searchReqIdRef = useRef<number>(0);

  const isDirectUrlQuery = (s: string) =>
    /^(https?:\/\/|www\.|(?:music\.)?youtube\.com\/|youtu\.be\/|(?:on\.|m\.)?soundcloud\.com\/|audius\.co\/)/i.test(
      s.trim()
    );

  // Sync with external query from top custom titlebar with debounce & URL fast-path
  useEffect(() => {
    if (initialQuery === undefined) return;
    if (initialQuery !== query) {
      setQuery(initialQuery);
    }
    const trimmed = initialQuery.trim();
    if (!trimmed) {
      if (!activeBrowseCategory) {
        searchReqIdRef.current += 1;
        setResults([]);
        setLoading(false);
      }
      return;
    }
    setActiveBrowseCategory(null);
    const delayMs = isDirectUrlQuery(trimmed) ? 40 : 260;
    const timer = setTimeout(() => {
      doSearch(trimmed, filter);
    }, delayMs);
    return () => clearTimeout(timer);
  }, [initialQuery]);

  const addToSearchHistory = (term?: string | null) => {
    if (!term) return;
    const clean = term.trim();
    if (!clean || clean.length < 2) return;
    setSearchHistory(prev => {
      const next = [clean, ...prev.filter(item => item.toLowerCase() !== clean.toLowerCase())].slice(0, 15);
      try {
        localStorage.setItem('spytify_search_history', JSON.stringify(next));
        window.dispatchEvent(new Event('spytify:search-history-updated'));
      } catch {}
      return next;
    });
  };

  const clearSearchHistory = () => {
    setSearchHistory([]);
    setPlayedHistory([]);
    try {
      localStorage.removeItem('spytify_search_history');
      localStorage.removeItem('spytify_played_history');
      window.dispatchEvent(new Event('spytify:search-history-updated'));
    } catch {}
  };

  const recentArtists = React.useMemo(() => {
    const set = new Set<string>();
    if (currentTrack?.artist) {
      const a = currentTrack.artist.trim();
      if (a && a !== 'Unknown Artist' && a.length > 1) set.add(a);
    }
    for (const t of localTracks) {
      if (t.artist && t.artist.trim() && t.artist.trim() !== 'Unknown Artist') {
        set.add(t.artist.trim());
        if (set.size >= 5) break;
      }
    }
    return Array.from(set);
  }, [localTracks, currentTrack]);

  const dynamicSuggestions = React.useMemo(() => {
    const list: Array<{ text: string; type: 'search' | 'played_artist' | 'played_track' | 'trending' }> = [];
    const added = new Set<string>();

    const pushItem = (item?: string | null, type: 'search' | 'played_artist' | 'played_track' | 'trending' = 'trending') => {
      if (!item) return;
      const clean = item.trim();
      const lower = clean.toLowerCase();
      if (clean && !added.has(lower)) {
        added.add(lower);
        list.push({ text: clean, type });
      }
    };

    // 1. User's explicitly searched terms
    searchHistory.forEach(s => pushItem(s, 'search'));

    // 2. Artists from recently played songs (prioritize diverse artists user listens to)
    playedHistory.forEach(p => {
      if (p.artist && p.artist !== 'Unknown Artist' && p.artist.length > 1) {
        pushItem(p.artist, 'played_artist');
      }
    });

    // 3. Current playing artist & local track artists
    recentArtists.forEach(a => pushItem(a, 'played_artist'));

    // 4. Songs recently listened to by user
    playedHistory.forEach(p => {
      if (p.title && p.title.length > 1) {
        pushItem(p.title, 'played_track');
      }
    });

    if (currentTrack?.title) {
      pushItem(currentTrack.title, 'played_track');
    }

    // 5. Fallback trending
    POPULAR.forEach(p => pushItem(p, 'trending'));

    return list.slice(0, 12);
  }, [searchHistory, playedHistory, recentArtists, currentTrack]);

  // Close suggestions when clicking anywhere outside the search container
  useEffect(() => {
    const handleClickOutside = (e: MouseEvent | TouchEvent) => {
      if (searchContainerRef.current && !searchContainerRef.current.contains(e.target as Node)) {
        setShowSuggestions(false);
        setIsTyping(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    document.addEventListener('touchstart', handleClickOutside);
    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
      document.removeEventListener('touchstart', handleClickOutside);
    };
  }, []);

  // Debounced auto-complete keyword suggestions only when actively typing
  useEffect(() => {
    if (!isTyping) {
      setShowSuggestions(false);
      return;
    }
    const q = query.trim();
    if (q.length < 2) {
      setSuggestions([]);
      setShowSuggestions(false);
      setSelectedIndex(-1);
      return;
    }

    const timer = setTimeout(async () => {
      try {
        const remoteSug = await invoke<string[]>('get_search_suggestions', { query: q });
        const localMatches = localTracks
          .filter(t => t.title.toLowerCase().includes(q.toLowerCase()) || t.artist.toLowerCase().includes(q.toLowerCase()))
          .map(t => t.title)
          .slice(0, 3);
        const spytifyArtistMatches = catalogArtists
          .filter(a => a.stage_name.toLowerCase().includes(q.toLowerCase()))
          .map(a => a.stage_name)
          .slice(0, 3);
        const combined = Array.from(new Set([...spytifyArtistMatches, ...localMatches, ...remoteSug])).slice(0, 7);
        setSuggestions(combined);
        if (combined.length > 0) {
          setShowSuggestions(true);
        }
      } catch (e) {
        console.error('Failed to get suggestions:', e);
      }
    }, 200);

    return () => clearTimeout(timer);
  }, [query, isTyping, localTracks, catalogArtists]);

  const doSearch = async (q: string, f: Filter) => {
    const trimmed = q.trim();
    if (!trimmed) return;
    const reqId = ++searchReqIdRef.current;
    setActiveBrowseCategory(null);
    addToSearchHistory(trimmed);
    setIsTyping(false);
    setShowSuggestions(false);
    const isUrl = isDirectUrlQuery(trimmed);
    if ((f === 'local' || f === 'spytify') && !isUrl) {
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      const effectiveSource = isUrl ? 'all' : (f === 'all' || f === 'spytify' || f === 'local' ? 'all' : f);
      const res = await onSearchOnline(trimmed, effectiveSource);
      if (reqId !== searchReqIdRef.current) return;
      // Keep raw multi-source pool up to 90 items so user can toggle source ticks cleanly without re-fetching
      setResults(res ? res.slice(0, 90) : []);
    } catch (err) {
      console.error(err);
    } finally {
      if (reqId === searchReqIdRef.current) {
        setLoading(false);
      }
    }
  };

  const handleSelectBrowseCategory = async (category: BrowseCategoryItem, overrideFilter?: Filter) => {
    const targetFilter = overrideFilter ?? filter;
    const reqId = ++searchReqIdRef.current;
    setActiveBrowseCategory(category);
    setIsTyping(false);
    setShowSuggestions(false);
    if (targetFilter === 'local') {
      setLoading(false);
      return;
    }
    setLoading(true);
    setResults([]);
    try {
      const fetchYoutubeOrChart = async (): Promise<SearchResult[]> => {
        if (category.trendingCategory) {
          try {
            const chartHits = await invoke<SearchResult[]>('get_trending_hits', {
              category: category.trendingCategory,
            });
            if (chartHits && chartHits.length > 0) return chartHits;
          } catch {}
        }
        return (await onSearchOnline(category.searchQuery, 'youtube')) || [];
      };

      let fetched: SearchResult[] = [];
      if (targetFilter === 'all') {
        const [ytSettled, scSettled, auSettled] = await Promise.allSettled([
          fetchYoutubeOrChart(),
          onSearchOnline(category.multiSourceQuery, 'soundcloud'),
          onSearchOnline(category.multiSourceQuery, 'audius'),
        ]);
        const pool = [
          ...(ytSettled.status === 'fulfilled' ? ytSettled.value || [] : []),
          ...(scSettled.status === 'fulfilled' ? scSettled.value || [] : []),
          ...(auSettled.status === 'fulfilled' ? auSettled.value || [] : []),
        ];
        const seen = new Set<string>();
        for (const item of pool) {
          if (!item || !item.url_or_id) continue;
          const key = `${item.source}::${item.url_or_id.trim().toLowerCase()}`;
          if (seen.has(key)) continue;
          seen.add(key);
          fetched.push(item);
        }
      } else if (targetFilter === 'soundcloud' || targetFilter === 'audius') {
        fetched = (await onSearchOnline(category.multiSourceQuery, targetFilter)) || [];
      } else {
        fetched = await fetchYoutubeOrChart();
      }

      if (reqId !== searchReqIdRef.current) return;
      setResults(fetched.slice(0, 90));
    } catch (err) {
      console.error('Browse category load failed:', err);
    } finally {
      if (reqId === searchReqIdRef.current) {
        setLoading(false);
      }
    }
  };

  const handleSubmit = (e: React.FormEvent) => { 
    e.preventDefault(); 
    doSearch(query, filter); 
  };
  
  const handleFilterChange = (f: Filter) => { 
    setFilter(f); 
    if (f === 'spytify') {
      setActiveBrowseCategory(null);
      return;
    }
    if (query.trim()) {
      doSearch(query, f);
    } else if (activeBrowseCategory && f !== 'local') {
      handleSelectBrowseCategory(activeBrowseCategory, f);
    }
  };
  
  const handleQuick = (term: string) => { 
    setQuery(term); 
    addToSearchHistory(term);
    doSearch(term, filter); 
  };

  const handleKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Escape') {
      setShowSuggestions(false);
      inputRef.current?.blur();
      return;
    }

    if (!showSuggestions || suggestions.length === 0) return;

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setSelectedIndex(prev => (prev + 1) % suggestions.length);
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      setSelectedIndex(prev => (prev <= 0 ? suggestions.length - 1 : prev - 1));
    } else if (e.key === 'Enter') {
      if (selectedIndex >= 0 && selectedIndex < suggestions.length) {
        e.preventDefault();
        const chosen = suggestions[selectedIndex];
        setQuery(chosen);
        setShowSuggestions(false);
        doSearch(chosen, filter);
      }
    }
  };

  const filteredLocal = localTracks.filter(t =>
    t.title.toLowerCase().includes(query.toLowerCase()) ||
    t.artist.toLowerCase().includes(query.toLowerCase())
  );

  const catalogQuery = query.trim().toLowerCase();
  const matchedCatalogArtists = catalogArtists
    .filter(artist =>
      !catalogQuery ||
      artist.stage_name.toLowerCase().includes(catalogQuery) ||
      artist.bio.toLowerCase().includes(catalogQuery)
    )
    .slice(0, 10);
  const matchedCatalogTracks = catalogTracks
    .filter(track =>
      filter === 'spytify'
        ? !catalogQuery || `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(catalogQuery)
        : Boolean(catalogQuery) &&
          `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(catalogQuery)
    )
    .slice(0, filter === 'spytify' ? 30 : 12);

  const onlineSourceCounts = React.useMemo(() => {
    const counts: Record<OnlineSource, number> = { youtube: 0, soundcloud: 0, audius: 0 };
    for (const r of results) {
      if (r.source === 'youtube' || r.source === 'soundcloud' || r.source === 'audius') {
        counts[r.source] += 1;
      }
    }
    return counts;
  }, [results]);

  const displayedOnlineResults = React.useMemo(() => {
    if (results.length === 0) return [];
    const trimmed = query.trim();
    const isUrl = trimmed ? isDirectUrlQuery(trimmed) : false;
    if (filter === 'all' && !isUrl) {
      const enabledSet = new Set<string>(enabledOnlineSources);
      const filtered = results.filter(r => enabledSet.has(r.source));
      return interleaveSearchResults(filtered, 48);
    }
    return results.slice(0, 48);
  }, [results, filter, query, enabledOnlineSources]);

  const sourceIcon = (source: string, sm = false) => {
    const cls = sm ? 'w-3 h-3' : 'w-3.5 h-3.5';
    if (source === 'youtube') return <YoutubeIcon className={cls} />;
    if (source === 'soundcloud') return <SoundCloudIcon className={cls} />;
    if (source === 'audius') return <AudiusIcon className={cls} />;
    if (source === 'catalog') return <SpyJamIcon className={cls} style={{ backgroundColor: '#ffffff' }} />;
    return <Disc3 className={`${cls} text-white`} />;
  };

  const filters: { id: Filter; label: string; icon?: React.ReactNode }[] = [
    { id: 'all', label: getTranslation(language, 'search.filterAll') },
    { id: 'youtube', label: getTranslation(language, 'search.filterYoutube'), icon: <YoutubeIcon className="w-3 h-3" /> },
    { id: 'soundcloud', label: getTranslation(language, 'search.filterSoundcloud'), icon: <SoundCloudIcon className="w-3 h-3" /> },
    { id: 'audius', label: getTranslation(language, 'search.filterAudius'), icon: <AudiusIcon className="w-3 h-3" /> },
    { id: 'spytify', label: 'Spytify', icon: <SpyJamIcon className="w-3.5 h-3.5" /> },
    { id: 'local', label: getTranslation(language, 'search.filterLocal') },
  ];

  return (
    <div className="flex-1 w-full pb-0">
      {/* Desktop Search Header: Trên desktop chỉ hiển thị tiêu đề và trạng thái, dùng ô search trên thanh window */}
      <div className="hidden md:flex items-center justify-between mb-4 pb-1">
        <div className="flex items-center gap-2.5">
          <Search className="w-4 h-4 text-zinc-400" />
          <h2 className="text-base font-semibold text-white tracking-tight">
            {getTranslation(language, 'search.title')}
          </h2>
          {activeBrowseCategory ? (
            <span className="text-xs text-zinc-400 font-normal">
              — {getBrowseCategoryLabel(activeBrowseCategory, language)}
            </span>
          ) : query.trim() ? (
            <span className="text-xs text-zinc-400 font-normal">
              — {pickLang(language, { vi: 'Kết quả cho:', en: 'Results for:', ja: '検索結果:', zh: '搜索结果:', ko: '검색 결과:' })} <span className="text-zinc-200 font-medium font-mono">"{query}"</span>
            </span>
          ) : null}
        </div>
        {loading && (
          <div className="flex items-center gap-2 text-xs text-zinc-400">
            <Loader2 className="w-3.5 h-3.5 animate-spin" />
            <span>{pickLang(language, { vi: 'Đang tìm kiếm...', en: 'Searching...', ja: '検索中...', zh: '正在搜索...', ko: '검색 중...' })}</span>
          </div>
        )}
      </div>

      {/* Mobile Search Bar: Giữ lại trên điện thoại (màn hình nhỏ) */}
      <div className="w-full max-w-4xl xl:max-w-5xl mb-4 md:hidden">
        <h2 className="text-lg font-bold tracking-tight text-white mb-3">
          {getTranslation(language, 'search.title')}
        </h2>
        <div className="relative z-10" ref={searchContainerRef}>
          <form onSubmit={handleSubmit} className="relative flex items-center">
            <Search className="w-4 h-4 text-zinc-500 absolute left-3.5 pointer-events-none" />
            <input
              ref={inputRef}
              type="text"
              value={query}
              onChange={e => {
                setQuery(e.target.value);
                setIsTyping(true);
              }}
              onKeyDown={handleKeyDown}
              placeholder={getTranslation(language, 'search.placeholder')}
              className="spytify-search-input w-full pl-10 pr-28 py-2.5 bg-zinc-900/80 hover:bg-zinc-900 focus:bg-zinc-900 text-white rounded-xl text-xs outline-none border border-white/10 transition-all"
              style={{ borderColor: query ? `${accentColor}80` : undefined }}
            />
            {query && (
              <button
                type="button"
                onClick={() => {
                  setQuery('');
                  setSuggestions([]);
                  setShowSuggestions(false);
                  setIsTyping(false);
                  inputRef.current?.focus();
                }}
                className="absolute right-16 p-1 text-zinc-400 hover:text-white transition-colors cursor-pointer"
                title={getTranslation(language, 'search.clear')}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
            <button
              type="submit"
              disabled={loading}
              style={{
                backgroundColor: accentColor,
                color: getContrastTextColor(accentColor),
              }}
              className="absolute right-1.5 px-3.5 py-1.5 hover:opacity-90 active:scale-95 disabled:opacity-50 text-[11px] font-semibold rounded-lg cursor-pointer transition-all flex items-center gap-1.5"
            >
              {loading ? <Loader2 className="w-3 h-3 animate-spin" /> : getTranslation(language, 'search.btn')}
            </button>
          </form>

          {/* Keyword Suggestions Dropdown */}
          {showSuggestions && suggestions.length > 0 && (
            <div 
              className="absolute top-full left-0 right-0 mt-2 py-1.5 rounded-xl bg-zinc-900 border border-white/10 shadow-2xl z-50 font-sans"
            >
              <div className="px-3.5 py-1.5 text-[10px] font-mono font-medium text-zinc-400 flex items-center justify-between border-b border-white/5 mb-1">
                <span className="flex items-center gap-1.5">
                  <Search className="w-3 h-3 text-zinc-400" />
                  {getTranslation(language, 'search.suggestions')}
                </span>
                <span className="text-[9px] text-zinc-500 font-normal">ESC</span>
              </div>
              <div className="max-h-72 overflow-y-auto">
                {suggestions.map((sug, idx) => (
                  <div
                    key={idx}
                    onMouseDown={() => {
                      setQuery(sug);
                      setShowSuggestions(false);
                      doSearch(sug, filter);
                    }}
                    className={`px-3.5 py-2 text-xs flex items-center justify-between cursor-pointer transition-colors ${
                      selectedIndex === idx 
                        ? 'bg-white/10 text-white font-medium' 
                        : 'text-zinc-300 hover:text-white hover:bg-white/5'
                    }`}
                  >
                    <div className="flex items-center gap-2.5 overflow-hidden">
                      <Search className="w-3.5 h-3.5 text-zinc-500 flex-shrink-0" />
                      <span className="truncate">{sug}</span>
                    </div>
                    <ArrowUpRight className="w-3 h-3 text-zinc-500 opacity-0 group-hover:opacity-100 flex-shrink-0" />
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </div>

      {/* Filter Pills — Unslop: clean minimal monochrome / subtle borders, no glow */}
      <div className="w-full max-w-4xl xl:max-w-5xl mb-5">
        <div className="flex gap-1.5 flex-wrap">
          {filters.map(f => (
            <button
              key={f.id}
              onClick={() => handleFilterChange(f.id)}
              className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-medium transition-colors cursor-pointer border ${
                filter === f.id
                  ? 'bg-white text-zinc-950 font-semibold border-white'
                  : 'bg-zinc-900/60 text-zinc-400 hover:text-white hover:bg-zinc-800/80 border-white/5'
              }`}
            >
              {f.icon}{f.label}
            </button>
          ))}
        </div>

      </div>

      {!query.trim() && activeBrowseCategory && (
        <div
          data-keep-dark="true"
          className="relative mb-5 rounded-2xl overflow-hidden p-5 sm:p-6 shadow-xl border border-white/10"
          style={{
            background: `linear-gradient(118deg, ${activeBrowseCategory.bgHex} 0%, ${activeBrowseCategory.bgHex}b5 48%, #101016 100%)`,
          }}
        >
          <div className="relative z-10 flex flex-wrap items-center justify-between gap-4">
            <div className="space-y-2">
              <button
                type="button"
                onClick={() => {
                  searchReqIdRef.current += 1;
                  setActiveBrowseCategory(null);
                  setResults([]);
                  setLoading(false);
                }}
                className="inline-flex items-center gap-1.5 px-3 py-1 rounded-full bg-black/35 hover:bg-black/55 border border-white/15 text-xs font-semibold text-white cursor-pointer transition-colors"
              >
                <ArrowLeft className="w-3.5 h-3.5" />
                <span>{pickLang(language, { vi: 'Duyệt thể loại', en: 'Browse all', ja: 'すべて閲覧', zh: '浏览全部', ko: '모두 둘러보기' })}</span>
              </button>
              <h2 className="text-2xl sm:text-4xl font-black text-white tracking-tight drop-shadow-md">
                {getBrowseCategoryLabel(activeBrowseCategory, language)}
              </h2>
              <p className="text-xs text-white/80 font-medium">
                {loading
                  ? pickLang(language, {
                      vi: 'Đang tải danh sách bài hát...',
                      en: 'Loading genre tracks...',
                      ja: 'ジャンルの曲を読み込み中...',
                      zh: '正在加载分类曲目...',
                      ko: '장르 트랙 불러오는 중...',
                    })
                  : `${displayedOnlineResults.length} ${pickLang(language, {
                      vi: 'bài hát đề xuất',
                      en: 'recommended tracks',
                      ja: '件のおすすめ曲',
                      zh: '首推荐歌曲',
                      ko: '개 추천 곡',
                    })}`}
              </p>
            </div>

            {!loading && displayedOnlineResults.length > 0 && (
              <button
                type="button"
                onClick={() => onPlaySearchResult(displayedOnlineResults[0], displayedOnlineResults)}
                className="inline-flex items-center gap-2 px-5 py-2.5 rounded-full bg-white hover:bg-zinc-200 text-zinc-950 font-bold text-xs sm:text-sm shadow-xl cursor-pointer transition-transform hover:scale-105 active:scale-95"
              >
                <Play className="w-4 h-4 fill-current ml-0.5" />
                <span>{pickLang(language, { vi: 'Phát tất cả', en: 'Play All', ja: 'すべて再生', zh: '全部播放', ko: '모두 재생' })}</span>
              </button>
            )}
          </div>
        </div>
      )}

      {/* Browse all (Spotify-style vibrant genre grid with tilted artwork) */}
      {!query.trim() && !activeBrowseCategory && filter !== 'local' && filter !== 'spytify' && (
        <div className="mb-7">
          <div className="flex items-center justify-between mb-3.5">
            <h3 className="text-lg sm:text-xl font-black text-white tracking-tight">
              {pickLang(language, { vi: 'Duyệt theo thể loại', en: 'Browse all', ja: 'すべて閲覧', zh: '浏览全部', ko: '모두 둘러보기' })}
            </h3>
          </div>
          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 gap-3 sm:gap-4">
            {BROWSE_CATEGORIES.map((item) => (
              <button
                key={item.id}
                type="button"
                data-keep-dark="true"
                onClick={() => handleSelectBrowseCategory(item)}
                style={{ backgroundColor: item.bgHex }}
                className="relative h-[104px] sm:h-[124px] md:h-[132px] rounded-xl sm:rounded-2xl overflow-hidden p-3.5 sm:p-4 text-left cursor-pointer group transition-transform duration-200 hover:scale-[1.02] active:scale-[0.98] shadow-lg"
              >
                <div className="absolute inset-0 bg-gradient-to-br from-white/[0.1] via-transparent to-black/25 pointer-events-none" />
                <span className="relative z-10 block text-[15px] sm:text-lg font-black text-white leading-tight tracking-tight pr-14 sm:pr-16 drop-shadow-[0_1px_4px_rgba(0,0,0,0.35)]">
                  {getBrowseCategoryLabel(item, language)}
                </span>

                <div className="w-[72px] h-[72px] sm:w-[86px] sm:h-[86px] absolute -right-2 -bottom-2 rounded-lg overflow-hidden shadow-[0_8px_22px_rgba(0,0,0,0.45)] rotate-[24deg] group-hover:rotate-[19deg] group-hover:scale-105 transition-transform duration-300 bg-black/30 pointer-events-none">
                  <img
                    src={optimizeThumbnailUrl(item.coverUrl) || item.coverUrl}
                    alt={getBrowseCategoryLabel(item, language)}
                    referrerPolicy="no-referrer"
                    loading="lazy"
                    onError={(e) => handleImageError(e)}
                    className="w-full h-full object-cover"
                  />
                  <span className="absolute top-1 left-1 w-4 h-4 rounded-full bg-black/65 flex items-center justify-center">
                    <SpyJamIcon className="w-2.5 h-2.5" style={{ backgroundColor: '#ffffff' }} />
                  </span>
                </div>
              </button>
            ))}
          </div>
        </div>
      )}

      {(filter === 'all' || filter === 'spytify') && (matchedCatalogArtists.length > 0 || matchedCatalogTracks.length > 0) && (
        <div className="mb-7">
          <div className="flex items-center justify-between gap-2 mb-3.5">
            <h3 className="text-lg sm:text-xl font-black text-white tracking-tight flex items-center gap-2">
              <SpytifyBrandLogo className="w-5 h-5 rounded-md" iconClassName="w-full h-full" accentColor={accentColor} />
              {pickLang(language, { vi: 'Nghệ sĩ Spytify', en: 'Spytify Artists', ja: 'Spytify アーティスト', zh: 'Spytify 艺术家', ko: 'Spytify 아티스트' })}
            </h3>
            <span className="text-[10px] font-mono text-zinc-500 uppercase">
              {pickLang(language, { vi: 'Kho nhạc riêng', en: 'Official catalog', ja: '公式カタログ', zh: '官方曲库', ko: '공식 카탈로그' })}
            </span>
          </div>

          {matchedCatalogArtists.length > 0 && (
            <div className="flex gap-3.5 overflow-x-auto no-scrollbar pb-1 mb-4">
              {matchedCatalogArtists.map(artist => (
                <button
                  key={artist.id}
                  type="button"
                  onClick={() => {
                    if (onOpenCatalogArtist) {
                      onOpenCatalogArtist(artist);
                    } else {
                      setQuery(artist.stage_name);
                      void doSearch(artist.stage_name, filter);
                    }
                  }}
                  className="group w-40 sm:w-44 shrink-0 text-center rounded-2xl bg-transparent hover:bg-white/[0.06] p-3 transition-all cursor-pointer"
                >
                  <div className="w-full aspect-square rounded-full overflow-hidden mb-2.5 bg-[#09090c] shadow-lg shadow-black/40">
                    {artist.avatar_url ? (
                      <img src={artist.avatar_url} alt={artist.stage_name} className="w-full h-full object-cover transition-transform duration-300 group-hover:scale-105" onError={e => handleImageError(e, artist.stage_name)} />
                    ) : (
                      <span className="w-full h-full flex items-center justify-center text-zinc-500"><Music className="w-7 h-7" /></span>
                    )}
                  </div>
                  <p className="text-sm font-bold text-white truncate">{artist.stage_name}</p>
                  <p className="text-xs text-zinc-400 truncate mt-0.5">
                    {catalogTracks.filter(
                      t =>
                        t.artist_id === artist.id ||
                        (Boolean(artist.user_id) && t.created_by === artist.user_id) ||
                        t.artist.trim().toLowerCase() === artist.stage_name.trim().toLowerCase()
                    ).length}{' '}
                    {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                  </p>
                </button>
              ))}
            </div>
          )}

          {matchedCatalogTracks.length > 0 && (
            <div className="flex flex-col space-y-1">
              {matchedCatalogTracks.map((track, idx) => {
                const isMatchCurrent =
                  currentTrack &&
                  (currentTrack.id === track.id ||
                    (currentTrack.source === 'catalog' &&
                      currentTrack.title.toLowerCase().trim() === track.title.toLowerCase().trim()));
                const resolveCatalogTrackForAction = async (): Promise<Track | null> => {
                  const streamUrl = await getCatalogStreamUrl(track.id);
                  if (!streamUrl) return null;
                  const videoUrl = track.has_video ? await getCatalogVideoUrl(track.id) : null;
                  return catalogTrackToTrack(track, streamUrl, videoUrl);
                };
                return (
                  <div
                    key={track.id}
                    onClick={() => onPlayCatalogTrack?.(track)}
                    style={
                      isMatchCurrent
                        ? { borderColor: `${accentColor}`, backgroundColor: `${accentColor}14` }
                        : undefined
                    }
                    className={`flex items-center gap-3 px-3 py-2 rounded-xl border transition-colors cursor-pointer group ${
                      isMatchCurrent
                        ? ''
                        : 'bg-transparent hover:bg-white/[0.05] border-transparent'
                    }`}
                  >
                    {/* Index / Hover Play */}
                    <div className="w-6 flex items-center justify-center flex-shrink-0 text-[11px] font-mono text-zinc-500">
                      <span className="group-hover:hidden" style={isMatchCurrent ? { color: accentColor } : undefined}>
                        {idx + 1}
                      </span>
                      <Play className="w-3.5 h-3.5 hidden group-hover:block fill-current text-white" />
                    </div>
                    <div className="relative w-10 h-10 rounded-lg overflow-hidden flex-shrink-0 bg-[#16161e]">
                      {track.cover_url ? (
                        <img src={optimizeThumbnailUrl(track.cover_url, track.id)} alt={track.title} className="w-full h-full object-cover" onError={e => handleImageError(e, track.id)} loading="lazy" />
                      ) : (
                        <div className="w-full h-full flex items-center justify-center text-[#555]"><Music className="w-4 h-4" /></div>
                      )}
                    </div>
                    <div className="min-w-0 flex-1">
                      <p
                        className="text-xs sm:text-[13px] font-semibold text-white truncate transition-colors"
                        style={isMatchCurrent ? { color: accentColor } : undefined}
                      >
                        {sanitizeTrackTitle(track.title)}
                      </p>
                      <p className="text-[11px] text-zinc-400 truncate mt-0.5">{track.artist}</p>
                    </div>
                    <div className="flex items-center gap-2.5 flex-shrink-0">
                      <span className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-md bg-white/[0.05] text-[10px] font-mono uppercase text-zinc-400">
                        {sourceIcon('catalog', true)}
                        <span className="hidden xs:inline">SPYTIFY</span>
                      </span>
                      {track.duration_secs > 0 && (
                        <span className="text-[11px] font-mono text-zinc-500 w-10 text-right hidden sm:block">
                          {formatResultDuration(track.duration_secs)}
                        </span>
                      )}
                      {onPlayNext && (
                        <button
                          type="button"
                          onClick={async (e) => {
                            e.stopPropagation();
                            const resolved = await resolveCatalogTrackForAction();
                            if (!resolved) return;
                            onPlayNext(resolved);
                            flashQueuedBadge(`next_catalog_${track.id}`);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào đầu hàng chờ', en: 'Play next', ja: '次に再生', zh: '下一首播放', ko: '다음 곡으로 재생' })}
                        >
                          {queuedBadgeKey === `next_catalog_${track.id}` ? (
                            <Check className="w-3.5 h-3.5 text-emerald-400" />
                          ) : (
                            <ListStart className="w-3.5 h-3.5" />
                          )}
                        </button>
                      )}
                      {onAddToQueue && (
                        <button
                          type="button"
                          onClick={async (e) => {
                            e.stopPropagation();
                            const resolved = await resolveCatalogTrackForAction();
                            if (!resolved) return;
                            onAddToQueue(resolved);
                            flashQueuedBadge(`q_catalog_${track.id}`);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào hàng chờ', en: 'Add to queue', ja: 'キューに追加', zh: '添加到队列', ko: '대기열에 추가' })}
                        >
                          {queuedBadgeKey === `q_catalog_${track.id}` ? (
                            <Check className="w-3.5 h-3.5 text-emerald-400" />
                          ) : (
                            <ListPlus className="w-3.5 h-3.5" />
                          )}
                        </button>
                      )}
                      {onAddToAlbum && (
                        <button
                          type="button"
                          onClick={async (e) => {
                            e.stopPropagation();
                            const resolved = await resolveCatalogTrackForAction();
                            if (!resolved) return;
                            onAddToAlbum(resolved);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào album', en: 'Add to album', ja: 'アルバムに追加', zh: '添加到专辑', ko: '앨범에 추가' })}
                        >
                          <FolderPlus className="w-3.5 h-3.5" />
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      )}

      {loading && (
        <div className="flex items-center gap-2 text-xs text-[#888] py-8">
          <Loader2 className="w-4 h-4 animate-spin" style={{ color: accentColor }} />
          <span>{getTranslation(language, 'search.loading')}</span>
        </div>
      )}

      {/* Online results — vertical list with multi-source tick filters */}
      {filter !== 'local' && filter !== 'spytify' && results.length > 0 && (
        <div className="mb-6">
          <div className="flex flex-wrap items-center justify-between gap-2 mb-3 pb-1">
            <div className="flex items-center gap-2">
              <h3 className="text-xs font-bold text-white uppercase tracking-wider font-mono">
                {getTranslation(language, 'search.onlineResults')} ({displayedOnlineResults.length})
              </h3>
            </div>

            <div className="flex flex-wrap items-center gap-1.5">
              {filter === 'all' && !isDirectUrlQuery(query) && (
                <div
                  className="flex flex-wrap items-center gap-1"
                  role="group"
                  aria-label={pickLang(language, {
                    vi: 'Lọc nguồn vào danh sách & hàng đợi',
                    en: 'Filter sources for results & queue',
                    ja: '結果とキューのソースをフィルター',
                    zh: '筛选搜索结果与播放队列来源',
                    ko: '결과 및 대기열 소스 필터',
                  })}
                >
                  {([
                    { id: 'youtube' as OnlineSource, label: 'YouTube' },
                    { id: 'soundcloud' as OnlineSource, label: 'SoundCloud' },
                    { id: 'audius' as OnlineSource, label: 'Audius' },
                  ]).map(opt => {
                    const checked = enabledOnlineSources.includes(opt.id);
                    const count = onlineSourceCounts[opt.id];
                    return (
                      <button
                        key={opt.id}
                        type="button"
                        onClick={() => toggleOnlineSource(opt.id)}
                        title={pickLang(language, {
                          vi: `Tick để hiển thị & đưa nhạc ${opt.label} vào hàng đợi phát`,
                          en: `Toggle ${opt.label} tracks in results & queue`,
                          ja: `${opt.label}の曲を表示・キューに追加`,
                          zh: `勾选以显示并加入 ${opt.label} 曲目到队列`,
                          ko: `결과 및 대기열에 ${opt.label} 트랙 포함`,
                        })}
                        className={`inline-flex items-center gap-1.5 px-2 py-1 rounded-lg text-[11px] font-medium border transition-colors cursor-pointer ${
                          checked
                            ? 'bg-white/[0.08] text-white border-white/20 hover:bg-white/[0.12]'
                            : 'bg-zinc-900/50 text-zinc-500 border-white/[0.05] hover:text-zinc-300'
                        }`}
                      >
                        <span
                          className={`w-3.5 h-3.5 rounded-[4px] flex items-center justify-center border transition-colors ${
                            checked
                              ? 'bg-white text-zinc-950 border-white'
                              : 'bg-transparent border-zinc-600 text-transparent'
                          }`}
                        >
                          <Check className="w-2.5 h-2.5 stroke-[3]" />
                        </span>
                        {sourceIcon(opt.id, true)}
                        <span>{opt.label}</span>
                        <span className="text-[10px] font-mono text-zinc-400">({count})</span>
                      </button>
                    );
                  })}
                </div>
              )}

              {displayedOnlineResults.length > 0 && (
                <button
                  type="button"
                  onClick={() => {
                    const first = displayedOnlineResults[0];
                    if (first) onPlaySearchResult(first, displayedOnlineResults);
                  }}
                  className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-white hover:bg-zinc-200 text-zinc-950 transition-colors cursor-pointer"
                  title={pickLang(language, {
                    vi: 'Phát toàn bộ danh sách đang lọc vào hàng đợi',
                    en: 'Play filtered results as queue',
                    ja: '絞り込んだ結果をキューで再生',
                    zh: '将已筛选列表加入队列播放',
                    ko: '필터링된 결과를 대기열로 재생',
                  })}
                >
                  <ListMusic className="w-3.5 h-3.5" />
                  <span>{pickLang(language, { vi: 'Phát danh sách', en: 'Play Queue', ja: 'リスト再生', zh: '播放列表', ko: '목록 재생' })}</span>
                </button>
              )}
            </div>
          </div>

          {displayedOnlineResults.length === 0 ? (
            <div className="py-8 text-center text-xs text-zinc-500 border border-dashed border-white/[0.08] rounded-xl">
              {pickLang(language, {
                vi: 'Không có bài hát nào khớp với bộ lọc nguồn đã chọn. Hãy tick thêm nguồn ở trên.',
                en: 'No tracks match the selected source filters.',
                ja: '選択されたソースフィルターに一致する曲がありません。',
                zh: '没有曲目匹配所选来源，请在上方勾选更多来源。',
                ko: '선택한 소스 필터와 일치하는 곡이 없습니다.',
              })}
            </div>
          ) : (
            <div className="flex flex-col space-y-1">
              {displayedOnlineResults.map((r, i) => {
                const isMatchCurrent = currentTrack && (
                  r.url_or_id === currentTrack.path_or_url ||
                  r.title.toLowerCase().trim() === currentTrack.title.toLowerCase().trim()
                );
                const durationLabel = formatResultDuration(r.duration_secs);
                const isLiveRow = isTrackLiveBroadcast(r);
                return (
                  <div
                    key={`${r.source}_${r.url_or_id}_${i}`}
                    onClick={() => {
                      if (r.artist) addToSearchHistory(r.artist);
                      if (r.title) addToSearchHistory(r.title);
                      onPlaySearchResult(r, displayedOnlineResults);
                    }}
                    style={isMatchCurrent ? {
                      borderColor: `${accentColor}`,
                      backgroundColor: `${accentColor}14`
                    } : undefined}
                    className={`flex items-center gap-3 px-3 py-2 rounded-xl border transition-colors cursor-pointer group ${
                      isMatchCurrent
                        ? ''
                        : 'bg-transparent hover:bg-white/[0.05] border-transparent'
                    }`}
                  >
                    {/* Index / Hover Play */}
                    <div className="w-6 flex items-center justify-center flex-shrink-0 text-[11px] font-mono text-zinc-500">
                      <span className="group-hover:hidden" style={isMatchCurrent ? { color: accentColor } : undefined}>
                        {i + 1}
                      </span>
                      <Play className="w-3.5 h-3.5 hidden group-hover:block fill-current text-white" />
                    </div>

                    {/* Artwork */}
                    <div className="relative w-10 h-10 rounded-lg overflow-hidden flex-shrink-0 bg-[#16161e]">
                      {r.thumbnail ? (
                        <img
                          src={optimizeThumbnailUrl(r.thumbnail, r.url_or_id)}
                          alt={r.title}
                          referrerPolicy="no-referrer"
                          onError={(e) => handleImageError(e, r.url_or_id)}
                          loading="lazy"
                          decoding="async"
                          className="w-full h-full object-cover"
                        />
                      ) : (
                        <div className="w-full h-full flex items-center justify-center text-[#555]">
                          <Music className="w-4 h-4" />
                        </div>
                      )}
                    </div>

                    {/* Title & Artist */}
                    <div className="min-w-0 flex-1">
                      <p
                        className="text-xs sm:text-[13px] font-semibold text-white truncate transition-colors"
                        style={isMatchCurrent ? { color: accentColor } : undefined}
                      >
                        {sanitizeTrackTitle(r.title)}
                      </p>
                      <p className="text-[11px] text-zinc-400 truncate mt-0.5">{r.artist}</p>
                    </div>

                    {/* Right metadata cluster */}
                    <div className="flex items-center gap-2.5 flex-shrink-0">
                      <span className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-md bg-white/[0.05] text-[10px] font-mono uppercase text-zinc-400">
                        {sourceIcon(r.source, true)}
                        <span className="hidden xs:inline">{r.source}</span>
                      </span>

                      {isLiveRow ? (
                        <span className="hidden sm:inline-flex">
                          <SourceBadge kind="live" label="LIVE" size="sm" />
                        </span>
                      ) : durationLabel ? (
                        <span className="text-[11px] font-mono text-zinc-500 w-10 text-right hidden sm:block">
                          {durationLabel}
                        </span>
                      ) : null}

                      {onPlayNext && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onPlayNext(searchResultToTrack(r));
                            flashQueuedBadge(`next_${r.source}_${r.url_or_id}`);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào đầu hàng chờ', en: 'Play next', ja: '次に再生', zh: '下一首播放', ko: '다음 곡으로 재생' })}
                        >
                          {queuedBadgeKey === `next_${r.source}_${r.url_or_id}` ? (
                            <Check className="w-3.5 h-3.5 text-emerald-400" />
                          ) : (
                            <ListStart className="w-3.5 h-3.5" />
                          )}
                        </button>
                      )}

                      {onAddToQueue && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onAddToQueue(searchResultToTrack(r));
                            flashQueuedBadge(`q_${r.source}_${r.url_or_id}`);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào hàng chờ', en: 'Add to queue', ja: 'キューに追加', zh: '添加到队列', ko: '대기열에 추가' })}
                        >
                          {queuedBadgeKey === `q_${r.source}_${r.url_or_id}` ? (
                            <Check className="w-3.5 h-3.5 text-emerald-400" />
                          ) : (
                            <ListPlus className="w-3.5 h-3.5" />
                          )}
                        </button>
                      )}

                      {onAddToAlbum && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onAddToAlbum(searchResultToTrack(r));
                          }}
                          className="p-1.5 rounded-lg text-zinc-500 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                          title={pickLang(language, { vi: 'Thêm vào Album', en: 'Add to Album', ja: 'アルバムに追加', zh: '添加到专辑', ko: '앨범에 추가' })}
                        >
                          <FolderPlus className="w-3.5 h-3.5" />
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* Local tracks matched — vertical list matching online results */}
      {(Boolean(query.trim()) || filter === 'local') && filter !== 'youtube' && filter !== 'soundcloud' && filter !== 'audius' && filter !== 'spytify' && filteredLocal.length > 0 && (
        <div className="mb-6">
          <div className="flex items-center justify-between gap-2 mb-3 pb-1">
            <h3 className="text-xs font-bold text-white uppercase tracking-wider font-mono">
              {getTranslation(language, 'nav.localMusic')} ({filteredLocal.length})
            </h3>
          </div>
          <div className="flex flex-col space-y-1">
            {filteredLocal.map((t, i) => {
              const isActive = Boolean(
                currentTrack &&
                  (currentTrack.id === t.id ||
                    (Boolean(t.path_or_url) && t.path_or_url === currentTrack.path_or_url))
              );
              const durationLabel = formatResultDuration(t.duration_secs);
              return (
                <div
                  key={t.id}
                  onClick={() => {
                    if (t.artist) addToSearchHistory(t.artist);
                    if (t.title) addToSearchHistory(t.title);
                    onTrackSelect(t);
                  }}
                  style={isActive ? { borderColor: `${accentColor}`, backgroundColor: `${accentColor}14` } : undefined}
                  className={`flex items-center gap-3 px-3 py-2 rounded-xl border transition-colors cursor-pointer group ${
                    isActive
                      ? ''
                      : 'bg-transparent hover:bg-white/[0.05] border-transparent'
                  }`}
                >
                  {/* Index / Hover Play */}
                  <div className="w-6 flex items-center justify-center flex-shrink-0 text-[11px] font-mono text-zinc-500">
                    <span className="group-hover:hidden" style={isActive ? { color: accentColor } : undefined}>
                      {i + 1}
                    </span>
                    <Play className="w-3.5 h-3.5 hidden group-hover:block fill-current text-white" />
                  </div>

                  {/* Artwork */}
                  <div className="relative w-10 h-10 rounded-lg overflow-hidden flex-shrink-0 bg-[#16161e]">
                    {t.cover_art ? (
                      <img
                        src={optimizeThumbnailUrl(t.cover_art, t.path_or_url || t.id)}
                        alt={t.title}
                        referrerPolicy="no-referrer"
                        onError={(e) => handleImageError(e, t.path_or_url || t.id)}
                        loading="lazy"
                        decoding="async"
                        className="w-full h-full object-cover"
                      />
                    ) : (
                      <div className="w-full h-full flex items-center justify-center text-[#555]">
                        <Music className="w-4 h-4" />
                      </div>
                    )}
                  </div>

                  {/* Title & Artist */}
                  <div className="min-w-0 flex-1">
                    <p
                      className="text-xs sm:text-[13px] font-semibold text-white truncate transition-colors"
                      style={isActive ? { color: accentColor } : undefined}
                    >
                      {sanitizeTrackTitle(t.title)}
                    </p>
                    <p className="text-[11px] text-zinc-400 truncate mt-0.5">{t.artist}</p>
                  </div>

                  {/* Right metadata & action cluster */}
                  <div className="flex items-center gap-2.5 flex-shrink-0">
                    <span className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-md bg-white/[0.05] text-[10px] font-mono uppercase text-zinc-400">
                      {sourceIcon('local', true)}
                      <span className="hidden xs:inline">LOSSLESS</span>
                    </span>

                    {durationLabel && (
                      <span className="text-[11px] font-mono text-zinc-500 w-10 text-right hidden sm:block">
                        {durationLabel}
                      </span>
                    )}

                    {onPlayNext && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onPlayNext(t);
                          flashQueuedBadge(`local_next_${t.id}`);
                        }}
                        className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                        title={pickLang(language, { vi: 'Thêm vào đầu hàng chờ', en: 'Play next', ja: '次に再生', zh: '下一首播放', ko: '다음 곡으로 재생' })}
                      >
                        {queuedBadgeKey === `local_next_${t.id}` ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <ListStart className="w-3.5 h-3.5" />}
                      </button>
                    )}

                    {onAddToQueue && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onAddToQueue(t);
                          flashQueuedBadge(`local_q_${t.id}`);
                        }}
                        className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                        title={pickLang(language, { vi: 'Thêm vào hàng chờ', en: 'Add to queue', ja: 'キューに追加', zh: '添加到队列', ko: '대기열에 추가' })}
                      >
                        {queuedBadgeKey === `local_q_${t.id}` ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <ListPlus className="w-3.5 h-3.5" />}
                      </button>
                    )}

                    {onAddToAlbum && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onAddToAlbum(t);
                        }}
                        className="p-1.5 rounded-lg text-zinc-500 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
                        title={pickLang(language, { vi: 'Thêm vào Album', en: 'Add to Album', ja: 'アルバムに追加', zh: '添加到专辑', ko: '앨범에 추가' })}
                      >
                        <FolderPlus className="w-3.5 h-3.5" />
                      </button>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
};
