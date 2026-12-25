import React, { useState, useEffect, useRef } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { 
  MoreHorizontal, ChevronLeft, ChevronRight, Home, Search, History,
  Minus, Square, Copy, X, Globe, User as UserIcon, Radio,
  Sparkles, Settings, ExternalLink, LogOut, Check, Layers, AudioLines
} from 'lucide-react';
import { ViewType, User } from '../types';
import { LanguageCode, getTranslation, normalizeLanguageCode } from '../locales/i18n';

interface CustomTitleBarProps {
  currentView: ViewType;
  onNavigateView: (view: ViewType) => void;
  canGoBack: boolean;
  canGoForward: boolean;
  onGoBack: () => void;
  onGoForward: () => void;
  searchQuery: string;
  onSearchChange: (query: string) => void;
  currentUser: User | null;
  onOpenAuth: () => void;
  onOpenProfile: () => void;
  onOpenConnectModal?: () => void;
  isConnectHostActive?: boolean;
  isConnectClientActive?: boolean;
  language: LanguageCode;
  onLanguageChange: (lang: LanguageCode) => void;
  themeMode?: 'dark' | 'light';
  isTauriApp: boolean;
  onOpenWebsite: () => void;
  accentColor?: string;
  onOpenWhatsNew?: () => void;
}

const CustomTitleBarInner: React.FC<CustomTitleBarProps> = ({
  currentView,
  onNavigateView,
  canGoBack,
  canGoForward,
  onGoBack,
  onGoForward,
  searchQuery,
  onSearchChange,
  currentUser,
  onOpenAuth,
  onOpenProfile,
  onOpenConnectModal,
  isConnectHostActive,
  isConnectClientActive,
  language,
  onLanguageChange,
  themeMode = 'dark',
  isTauriApp,
  onOpenWebsite,
  accentColor = '#ff2a55',
  onOpenWhatsNew,
}) => {
  const isLight = themeMode === 'light';
  const [isMaximized, setIsMaximized] = useState(false);
  const [isMenuOpen, setIsMenuOpen] = useState(false);
  const [isLangOpen, setIsLangOpen] = useState(false);
  const [isSearchExpanded, setIsSearchExpanded] = useState(false);
  const [isHistoryDropdownOpen, setIsHistoryDropdownOpen] = useState(false);
  const [searchHistory, setSearchHistory] = useState<string[]>(() => {
    try {
      const raw = localStorage.getItem('spytify_search_history');
      const parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed)
        ? parsed.filter((s): s is string => typeof s === 'string' && s.trim().length > 0)
        : [];
    } catch {
      return [];
    }
  });
  const menuRef = useRef<HTMLDivElement>(null);
  const langRef = useRef<HTMLDivElement>(null);
  const searchInputRef = useRef<HTMLInputElement>(null);
  const searchContainerRef = useRef<HTMLDivElement>(null);
  const searchWrapperRef = useRef<HTMLDivElement>(null);

  const readSearchHistory = () => {
    try {
      const raw = localStorage.getItem('spytify_search_history');
      const parsed = raw ? JSON.parse(raw) : [];
      setSearchHistory(
        Array.isArray(parsed)
          ? parsed.filter((s): s is string => typeof s === 'string' && s.trim().length > 0)
          : []
      );
    } catch {
      setSearchHistory([]);
    }
  };

  useEffect(() => {
    const onSync = () => readSearchHistory();
    window.addEventListener('spytify:search-history-updated', onSync);
    window.addEventListener('storage', onSync);
    return () => {
      window.removeEventListener('spytify:search-history-updated', onSync);
      window.removeEventListener('storage', onSync);
    };
  }, []);

  const persistSearchHistory = (next: string[]) => {
    setSearchHistory(next);
    try {
      if (next.length === 0) {
        localStorage.removeItem('spytify_search_history');
      } else {
        localStorage.setItem('spytify_search_history', JSON.stringify(next));
      }
      window.dispatchEvent(new Event('spytify:search-history-updated'));
    } catch {}
  };

  const removeHistoryItem = (term: string) => {
    persistSearchHistory(searchHistory.filter(item => item.toLowerCase() !== term.toLowerCase()));
  };

  const clearAllHistory = () => {
    persistSearchHistory([]);
  };

  const lastNonSearchViewRef = useRef<ViewType>(currentView !== 'search' ? currentView : 'library');

  // Track last non-search view & auto-collapse search when navigating away with empty query
  useEffect(() => {
    if (currentView !== 'search') {
      lastNonSearchViewRef.current = currentView;
      if (!searchQuery.trim()) {
        setIsSearchExpanded(false);
      }
    }
  }, [currentView, searchQuery]);

  // Click outside to collapse search if empty and not in search view
  useEffect(() => {
    const handleClickOutside = (e: MouseEvent) => {
      if (
        searchWrapperRef.current &&
        !searchWrapperRef.current.contains(e.target as Node)
      ) {
        setIsHistoryDropdownOpen(false);
        if (!searchQuery.trim() && currentView !== 'search') {
          setIsSearchExpanded(false);
        }
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, [searchQuery, currentView]);

  // Sync maximized state on Tauri desktop
  useEffect(() => {
    if (!isTauriApp) return;
    let isCancelled = false;
    let unlistenResize: (() => void) | null = null;

    const initWindowState = async () => {
      try {
        const { getCurrentWebviewWindow } = await import('@tauri-apps/api/webviewWindow');
        const appWindow = getCurrentWebviewWindow();
        if (isCancelled) return;
        const max = await appWindow.isMaximized();
        if (!isCancelled) setIsMaximized(max);

        const unlisten = await appWindow.onResized(async () => {
          if (!isCancelled) {
            setIsMaximized(await appWindow.isMaximized());
          }
        });
        unlistenResize = unlisten;
      } catch {}
    };

    initWindowState();

    return () => {
      isCancelled = true;
      if (unlistenResize) unlistenResize();
    };
  }, [isTauriApp]);

  // Click outside to close menus
  useEffect(() => {
    const handleClickOutside = (e: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) {
        setIsMenuOpen(false);
      }
      if (langRef.current && !langRef.current.contains(e.target as Node)) {
        setIsLangOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  const handleMinimize = async () => {
    try {
      const { getCurrentWindow } = await import('@tauri-apps/api/window');
      await getCurrentWindow().minimize();
    } catch {
      try {
        const { getCurrentWebviewWindow } = await import('@tauri-apps/api/webviewWindow');
        await getCurrentWebviewWindow().minimize();
      } catch {}
    }
  };

  const handleToggleMaximize = async () => {
    try {
      const { getCurrentWindow } = await import('@tauri-apps/api/window');
      const win = getCurrentWindow();
      await win.toggleMaximize();
      setIsMaximized(await win.isMaximized());
    } catch {
      try {
        const { getCurrentWebviewWindow } = await import('@tauri-apps/api/webviewWindow');
        const win = getCurrentWebviewWindow();
        await win.toggleMaximize();
        setIsMaximized(await win.isMaximized());
      } catch {}
    }
  };

  const handleClose = async () => {
    try {
      const { getCurrentWindow } = await import('@tauri-apps/api/window');
      await getCurrentWindow().close();
    } catch {
      try {
        const { getCurrentWebviewWindow } = await import('@tauri-apps/api/webviewWindow');
        await getCurrentWebviewWindow().close();
      } catch {}
    }
  };

  const handleSearchFocus = () => {
    setIsSearchExpanded(true);
    readSearchHistory();
    setIsHistoryDropdownOpen(true);
    if (currentView !== 'search') {
      onNavigateView('search');
    }
  };

  const handleCollapseSearch = () => {
    setIsSearchExpanded(false);
    setIsHistoryDropdownOpen(false);
    searchInputRef.current?.blur();
    if (searchQuery) {
      onSearchChange('');
    }
    if (currentView === 'search') {
      onNavigateView(lastNonSearchViewRef.current || 'library');
    }
  };

  const isSearchActive = isSearchExpanded || Boolean(searchQuery.trim()) || currentView === 'search';

  const languages: { code: LanguageCode; label: string; flag: string }[] = [
    { code: 'vi', label: 'Tiếng Việt', flag: '🇻🇳' },
    { code: 'en-US', label: 'English', flag: '🇺🇸' },
    { code: 'ja', label: '日本語', flag: '🇯🇵' },
    { code: 'zh-CN', label: '中文', flag: '🇨🇳' },
    { code: 'ko', label: '한국어', flag: '🇰🇷' },
  ];

  const handleStartDragging = (e: React.MouseEvent) => {
    if (!isTauriApp || e.button !== 0 || e.detail >= 2) return;
    const target = e.target as HTMLElement;
    if (target.closest('button, input, select, textarea, [role="button"], a, .no-drag')) return;
    try {
      getCurrentWindow().startDragging();
    } catch {}
  };

  const handleHeaderDoubleClick = (e: React.MouseEvent) => {
    if (!isTauriApp) return;
    const target = e.target as HTMLElement;
    if (target.closest('button, input, select, textarea, [role="button"], a, .no-drag')) return;
    handleToggleMaximize();
  };

  return (
    <header
      className={`hidden md:flex h-12 w-full items-center justify-between ${isTauriApp ? 'pl-3 pr-0' : 'px-3'} select-none border-b shrink-0 z-50 cursor-default ${
        themeMode === 'light'
          ? 'bg-slate-100 border-slate-200 text-slate-800'
          : 'bg-[#000000] border-[#181820] text-zinc-300'
      }`}
      style={{ WebkitAppRegion: 'drag' } as any}
      onMouseDown={handleStartDragging}
      onDoubleClick={isTauriApp ? handleHeaderDoubleClick : undefined}
    >
      {/* ─── LEFT: Logo / Menu & Navigation History ─── */}
      <div 
        className="flex items-center gap-1.5 shrink-0 no-drag" 
        style={{ WebkitAppRegion: 'no-drag' } as any}
      >
        {/* Menu Dropdown Button (•••) */}
        <div className="relative" ref={menuRef}>
          <button
            type="button"
            onClick={() => setIsMenuOpen(!isMenuOpen)}
            className="w-8 h-8 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
            title="Menu Spytify"
          >
            <MoreHorizontal className="w-4 h-4" />
          </button>

          {isMenuOpen && (
            <div className="absolute top-10 left-0 w-56 rounded-xl bg-[#141414] border border-white/10 shadow-2xl py-1.5 z-50 text-xs font-medium text-zinc-300 animate-fadeIn">
              <button
                type="button"
                onClick={() => {
                  onNavigateView('library');
                  setIsMenuOpen(false);
                }}
                className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-white/10 hover:text-white text-left transition-colors cursor-pointer"
              >
                <AudioLines className="w-4 h-4 text-emerald-400" />
                <span>{language === 'vi' ? 'Trang chủ & Smart DJ' : 'Home & Smart DJ'}</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  onNavigateView('search');
                  setIsMenuOpen(false);
                }}
                className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-white/10 hover:text-white text-left transition-colors cursor-pointer"
              >
                <Search className="w-4 h-4 text-zinc-400" />
                <span>{getTranslation(language, 'nav.search')}</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  onNavigateView('profile');
                  setIsMenuOpen(false);
                }}
                className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-white/10 hover:text-white text-left transition-colors cursor-pointer"
              >
                <Settings className="w-4 h-4 text-zinc-400" />
                <span>{getTranslation(language, 'nav.account')}</span>
              </button>
              {onOpenWhatsNew && (
                <button
                  type="button"
                  onClick={() => {
                    onOpenWhatsNew();
                    setIsMenuOpen(false);
                  }}
                  className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-amber-500/10 hover:text-amber-300 text-left transition-colors cursor-pointer text-amber-400 font-semibold"
                >
                  <Sparkles className="w-4 h-4 text-amber-400 animate-pulse" />
                  <span>{language === 'vi' ? 'Tính năng mới v1.1.8' : "What's New in v1.1.8"}</span>
                </button>
              )}
              <div className="my-1 border-t border-white/10" />
              <button
                type="button"
                onClick={() => {
                  onOpenWebsite();
                  setIsMenuOpen(false);
                }}
                className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-white/10 hover:text-white text-left transition-colors cursor-pointer"
              >
                <ExternalLink className="w-4 h-4 text-zinc-400" />
                <span>{getTranslation(language, 'website.headerBtn')}</span>
              </button>
              {isTauriApp && (
                <>
                  <div className="my-1 border-t border-white/10" />
                  <button
                    type="button"
                    onClick={handleClose}
                    className="w-full flex items-center gap-2.5 px-3 py-2 hover:bg-rose-500/20 hover:text-rose-300 text-left transition-colors cursor-pointer text-rose-400"
                  >
                    <LogOut className="w-4 h-4" />
                    <span>Thoát ứng dụng</span>
                  </button>
                </>
              )}
            </div>
          )}
        </div>

        {/* Navigation History: Back (<) & Forward (>) */}
        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={onGoBack}
            disabled={!canGoBack}
            className={`w-7 h-7 rounded-full flex items-center justify-center transition-all ${
              canGoBack
                ? 'text-zinc-200 hover:text-white bg-white/5 hover:bg-white/15 cursor-pointer'
                : 'text-zinc-600 bg-white/[0.02] cursor-not-allowed opacity-50'
            }`}
            title={language === 'vi' ? 'Quay lại' : 'Back'}
          >
            <ChevronLeft className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={onGoForward}
            disabled={!canGoForward}
            className={`w-7 h-7 rounded-full flex items-center justify-center transition-all ${
              canGoForward
                ? 'text-zinc-200 hover:text-white bg-white/5 hover:bg-white/15 cursor-pointer'
                : 'text-zinc-600 bg-white/[0.02] cursor-not-allowed opacity-50'
            }`}
            title={language === 'vi' ? 'Tiến lên' : 'Forward'}
          >
            <ChevronRight className="w-4 h-4" />
          </button>
        </div>
      </div>

      {/* ─── CENTER: Spotify-style Quick Home & Search Bar ─── */}
      <div 
        className="flex-1 min-w-0 flex items-center justify-start gap-2 max-w-[580px] px-2"
        style={{ WebkitAppRegion: 'drag' } as any}
      >
        {/* Quick Home Button (Round) */}
        <button
          type="button"
          style={{ WebkitAppRegion: 'no-drag' } as any}
          onClick={() => {
            onNavigateView('library');
            setIsSearchExpanded(false);
          }}
          className={`w-8 h-8 rounded-full flex items-center justify-center shrink-0 transition-transform active:scale-95 cursor-pointer no-drag ${
            currentView === 'library'
              ? 'bg-white text-black shadow-md'
              : 'bg-[#1f1f26] text-zinc-300 hover:text-white hover:bg-[#282832]'
          }`}
          title={language === 'vi' ? 'Trang chủ Spytify' : 'Spytify Home'}
        >
          <Home className="w-4 h-4 fill-current" />
        </button>

        {/* Smooth Carpet Unroll / Roll-up Search Pill */}
        <div
          ref={searchWrapperRef}
          className="relative flex-1 min-w-0 max-w-[500px] h-8 flex items-center justify-start"
        >
          <div 
            ref={searchContainerRef}
            data-tour="titlebar-search"
            onDoubleClick={(e) => e.stopPropagation()}
            className={`relative flex items-center justify-start h-8 rounded-full overflow-hidden no-drag select-none ${
              isLight
                ? isSearchActive
                  ? 'bg-[#fbfaf7] border border-[#bdb6a8] hover:border-[#9e9688] focus-within:border-[#1f242d]/60 focus-within:ring-2 focus-within:ring-[#1f242d]/10 shadow-[0_1px_3px_rgba(31,36,45,0.08)]'
                  : 'bg-[#fbfaf7] hover:bg-[#ffffff] border border-[#c9c2b5] hover:border-[#9e9688] shadow-[0_1px_2px_rgba(31,36,45,0.06)] cursor-pointer'
                : isSearchActive
                ? 'bg-[#1f1f26] border border-white/[0.12] hover:border-white/20 focus-within:border-white/30 focus-within:bg-[#262630] shadow-inner'
                : 'bg-[#1f1f26] hover:bg-[#282832] border border-transparent cursor-pointer'
            }`}
            style={{
              WebkitAppRegion: 'no-drag',
              width: '100%',
              maxWidth: isSearchActive ? '500px' : '32px',
              transition: 'max-width 420ms cubic-bezier(0.22, 1, 0.36, 1), background-color 260ms ease, border-color 260ms ease',
              willChange: 'max-width',
            } as any}
            onClick={() => {
              if (!isSearchActive) {
                setIsSearchExpanded(true);
                onNavigateView('search');
                setTimeout(() => searchInputRef.current?.focus(), 160);
              }
            }}
            title={!isSearchActive ? (language === 'vi' ? 'Tìm kiếm (Bấm để mở)' : 'Search') : undefined}
          >
            {/* Left-Anchored Magnifying Glass Icon Button */}
            <button
              type="button"
              onClick={(e) => {
                if (!isSearchActive) {
                  e.stopPropagation();
                  setIsSearchExpanded(true);
                  onNavigateView('search');
                  setTimeout(() => searchInputRef.current?.focus(), 160);
                } else {
                  searchInputRef.current?.focus();
                }
              }}
              className={`w-8 h-8 rounded-full flex items-center justify-center shrink-0 transition-colors duration-200 ${
                isLight
                  ? isSearchActive
                    ? 'text-[#1f242d]'
                    : 'text-[#3b4250] hover:text-[#1f242d]'
                  : isSearchActive
                  ? 'text-white'
                  : 'text-zinc-300 hover:text-white'
              }`}
            >
              <Search className="w-3.5 h-3.5" />
            </button>

            {/* Non-reflowing Search Input revealed left-to-right like unrolling a carpet */}
            <input
              ref={searchInputRef}
              type="text"
              value={searchQuery}
              onChange={(e) => {
                onSearchChange(e.target.value);
                setIsHistoryDropdownOpen(true);
              }}
              onFocus={handleSearchFocus}
              onClick={() => {
                readSearchHistory();
                setIsHistoryDropdownOpen(true);
              }}
              onKeyDown={(e) => {
                if (e.key === 'Escape') {
                  if (isHistoryDropdownOpen) {
                    setIsHistoryDropdownOpen(false);
                  } else {
                    handleCollapseSearch();
                  }
                } else if (e.key === 'Enter') {
                  const clean = searchQuery.trim();
                  if (clean.length >= 2) {
                    const next = [clean, ...searchHistory.filter(i => i.toLowerCase() !== clean.toLowerCase())].slice(0, 15);
                    persistSearchHistory(next);
                  }
                  setIsHistoryDropdownOpen(false);
                }
              }}
              placeholder={language === 'vi' ? 'Bạn muốn nghe gì?' : 'What do you want to play?'}
              tabIndex={isSearchActive ? 0 : -1}
              className={`min-w-[200px] flex-1 h-full text-xs font-medium bg-transparent focus:outline-none select-text transition-opacity duration-300 ease-out ${
                isLight ? 'text-[#1f242d]' : 'text-white placeholder-zinc-400'
              } ${
                isSearchActive 
                  ? 'opacity-100 pr-14 pointer-events-auto' 
                  : 'opacity-0 pr-0 pointer-events-none'
              }`}
            />

            {/* Trailing Action Buttons anchored to the moving right edge */}
            <div 
              className={`absolute inset-y-0 right-1 flex items-center gap-1 pr-1.5 transition-opacity duration-200 ease-out ${
                isSearchActive 
                  ? 'opacity-100 pointer-events-auto delay-100' 
                  : 'opacity-0 pointer-events-none delay-0'
              }`}
            >
              {searchQuery ? (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    onSearchChange('');
                    searchInputRef.current?.focus();
                  }}
                  className={`p-1 rounded-full cursor-pointer transition-colors ${
                    isLight
                      ? 'text-[#434a56] hover:text-[#1f242d] hover:bg-black/[0.06]'
                      : 'text-zinc-400 hover:text-white hover:bg-white/10'
                  }`}
                  title={language === 'vi' ? 'Xóa tìm kiếm' : 'Clear search'}
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              ) : (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    handleCollapseSearch();
                  }}
                  className={`p-1 rounded-full cursor-pointer transition-colors ${
                    isLight
                      ? 'text-[#434a56] hover:text-[#1f242d] hover:bg-black/[0.06]'
                      : 'text-zinc-400 hover:text-white hover:bg-white/10'
                  }`}
                  title={language === 'vi' ? 'Thu gọn ô tìm kiếm' : 'Collapse search'}
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              )}
              <div className={`w-[1px] h-3.5 my-auto ${isLight ? 'bg-[#1f242d]/15' : 'bg-white/15'}`} />
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  onNavigateView('library');
                  setIsSearchExpanded(false);
                  setIsHistoryDropdownOpen(false);
                }}
                className={`p-1 rounded-full cursor-pointer transition-colors ${
                  isLight
                    ? 'text-[#434a56] hover:text-[#1f242d] hover:bg-black/[0.06]'
                    : 'text-zinc-400 hover:text-white hover:bg-white/10'
                }`}
                title={language === 'vi' ? 'Khám phá / Browse' : 'Browse'}
              >
                <Layers className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>

          {isSearchActive && isHistoryDropdownOpen && searchHistory.length > 0 && (() => {
            const q = searchQuery.trim().toLowerCase();
            const filtered = q
              ? searchHistory.filter(item => item.toLowerCase().includes(q))
              : searchHistory;
            if (filtered.length === 0) return null;
            return (
              <div
                onMouseDown={(e) => e.preventDefault()}
                className={`absolute top-10 left-0 right-0 rounded-2xl border shadow-2xl py-2 z-[80] no-drag ${
                  isLight
                    ? 'bg-white border-slate-200 text-slate-800'
                    : 'bg-[#141414] border-white/[0.08] text-zinc-200'
                }`}
                style={{ WebkitAppRegion: 'no-drag' } as any}
              >
                <div className="flex items-center justify-between px-3.5 pb-1.5">
                  <span className="text-[11px] font-semibold uppercase tracking-wider text-zinc-400 flex items-center gap-1.5">
                    <History className="w-3.5 h-3.5" style={{ color: accentColor }} />
                    {language === 'vi' ? 'Tìm kiếm gần đây' : 'Recent searches'}
                  </span>
                  <button
                    type="button"
                    onClick={clearAllHistory}
                    className="text-[11px] text-zinc-400 hover:text-rose-400 transition-colors cursor-pointer"
                  >
                    {language === 'vi' ? 'Xóa lịch sử' : 'Clear'}
                  </button>
                </div>
                <div className="max-h-64 overflow-y-auto px-1.5 space-y-0.5">
                  {filtered.slice(0, 10).map((term) => (
                    <div
                      key={term}
                      className={`group flex items-center justify-between gap-2 px-2.5 py-1.5 rounded-xl transition-colors cursor-pointer ${
                        isLight ? 'hover:bg-slate-100' : 'hover:bg-white/[0.06]'
                      }`}
                      onClick={() => {
                        onSearchChange(term);
                        onNavigateView('search');
                        setIsHistoryDropdownOpen(false);
                      }}
                    >
                      <div className="flex items-center gap-2.5 min-w-0 flex-1">
                        <History className="w-3.5 h-3.5 text-zinc-500 shrink-0" />
                        <span className="text-xs font-medium truncate">{term}</span>
                      </div>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          removeHistoryItem(term);
                        }}
                        className="p-1 rounded-full text-zinc-500 hover:text-white hover:bg-white/10 opacity-0 group-hover:opacity-100 transition-opacity cursor-pointer shrink-0"
                        title={language === 'vi' ? 'Xóa mục này' : 'Remove'}
                      >
                        <X className="w-3 h-3" />
                      </button>
                    </div>
                  ))}
                </div>
              </div>
            );
          })()}
        </div>
      </div>

      {/* ─── RIGHT: Status, Language, Profile & Window Controls ─── */}
      <div 
        className="flex items-center gap-1 shrink-0 h-full no-drag"
        style={{ WebkitAppRegion: 'no-drag' } as any}
      >
        {/* Single Unified Spytify Connect Button on Window Bar (Pro UI monochrome pill) */}
        {onOpenConnectModal && (
          <button
            type="button"
            onClick={onOpenConnectModal}
            className={`hidden sm:flex items-center gap-1.5 h-8 px-3 rounded-full text-[11px] font-semibold border transition-colors cursor-pointer mr-1 ${
              isConnectHostActive || isConnectClientActive
                ? 'bg-white/[0.09] border-white/[0.16] text-white hover:bg-white/[0.14]'
                : 'bg-[#1f1f26] border-white/[0.08] text-zinc-300 hover:text-white hover:bg-[#282832] hover:border-white/[0.14]'
            }`}
            title={
              isConnectHostActive
                ? (language === 'vi' ? 'Spytify Remote: Trạm phát đang bật (Bấm để xem cài đặt)' : 'Spytify Remote: Broadcaster Active')
                : isConnectClientActive
                ? (language === 'vi' ? 'Spytify Remote: Đang kết nối điều khiển Desktop' : 'Spytify Remote: Connected to Desktop')
                : (language === 'vi' ? 'Spytify Remote: Điều khiển nhạc trên máy tính từ xa bằng điện thoại' : 'Spytify Remote: Control Desktop remotely from phone')
            }
          >
            <span
              className={`w-1.5 h-1.5 rounded-full shrink-0 ${
                isConnectHostActive || isConnectClientActive ? 'bg-emerald-400' : 'bg-zinc-600'
              }`}
            />
            <span>Remote</span>
          </button>
        )}

        {/* Language Switcher */}
        <div className="relative" ref={langRef}>
          <button
            type="button"
            onClick={() => setIsLangOpen(!isLangOpen)}
            className="w-8 h-8 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer text-xs"
            title={language === 'vi' ? 'Chọn ngôn ngữ' : 'Language'}
          >
            <Globe className="w-3.5 h-3.5" />
          </button>

          {isLangOpen && (
            <div className="absolute top-10 right-0 w-40 rounded-xl bg-[#141414] border border-white/10 shadow-2xl py-1 z-50 text-xs font-medium text-zinc-300 animate-fadeIn">
              {languages.map((l) => (
                <button
                  key={l.code}
                  type="button"
                  onClick={() => {
                    onLanguageChange(l.code);
                    setIsLangOpen(false);
                  }}
                  className={`w-full flex items-center justify-between px-3 py-1.5 hover:bg-white/10 transition-colors cursor-pointer text-left ${
                    normalizeLanguageCode(language) === l.code ? 'text-white font-bold bg-white/5' : 'text-zinc-400'
                  }`}
                >
                  <span className="flex items-center gap-2">
                    <span>{l.flag}</span>
                    <span>{l.label}</span>
                  </span>
                  {normalizeLanguageCode(language) === l.code && <Check className="w-3.5 h-3.5 text-emerald-400" />}
                </button>
              ))}
            </div>
          )}
        </div>

        {/* User Profile Avatar */}
        <button
          type="button"
          onClick={currentUser ? onOpenProfile : onOpenAuth}
          className="w-8 h-8 rounded-full overflow-hidden bg-[#1f1f26] border border-white/15 flex items-center justify-center text-zinc-300 hover:scale-105 transition-transform cursor-pointer shadow"
          title={currentUser ? (currentUser.display_name || currentUser.username || '') : (language === 'vi' ? 'Đăng nhập' : 'Sign in')}
        >
          {currentUser?.avatar ? (
            <img src={currentUser.avatar} alt="" referrerPolicy="no-referrer" className="w-full h-full object-cover" />
          ) : (
            <UserIcon className="w-4 h-4 text-zinc-400" />
          )}
        </button>

        {/* ─── NATIVE-STYLE WINDOW CONTROLS (Only for Desktop Tauri) ─── */}
        {isTauriApp && (
          <div className="flex items-center ml-2 h-full">
            {/* Minimize */}
            <button
              type="button"
              onClick={handleMinimize}
              className="w-12 h-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
              title={language === 'vi' ? 'Thu nhỏ' : 'Minimize'}
            >
              <Minus className="w-3.5 h-3.5" />
            </button>

            {/* Maximize / Restore */}
            <button
              type="button"
              onClick={handleToggleMaximize}
              className="w-12 h-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
              title={isMaximized ? (language === 'vi' ? 'Khôi phục cửa sổ' : 'Restore') : (language === 'vi' ? 'Phóng to' : 'Maximize')}
            >
              {isMaximized ? (
                <Copy className="w-3 h-3 rotate-180" />
              ) : (
                <Square className="w-3 h-3" />
              )}
            </button>

            {/* Close */}
            <button
              type="button"
              onClick={handleClose}
              className="w-12 h-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-[#e81123] transition-colors cursor-pointer"
              title={language === 'vi' ? 'Đóng ứng dụng' : 'Close'}
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        )}
      </div>
    </header>
  );
};

export const CustomTitleBar = React.memo(CustomTitleBarInner);
CustomTitleBar.displayName = 'CustomTitleBar';
