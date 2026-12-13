import React, { useEffect, useState } from 'react';
import { Loader2, Play, Headphones } from 'lucide-react';
import { SpyJamIcon } from '../Icons';
import { LanguageCode, pickLang } from '../../locales/i18n';
import { getContrastTextColor } from '../../utils/trackUtils';
import { getOrResolveArtistAvatar, RecentArtistItem } from '../../utils/artistAvatars';
import { RADIO_CARD_PALETTES } from './homeData';

interface HeroCarouselProps {
  heroArtists: RecentArtistItem[];
  loadingArtistMix: boolean;
  loadingArtistName: string;
  language: LanguageCode;
  accentColor: string;
  focusIndex: number;
  handlePlayArtistMixDirect: (artist: RecentArtistItem, palette: string) => void;
  handleOpenArtistMix: (artist: RecentArtistItem, palette: string) => void;
}

const HeroCarouselInner: React.FC<HeroCarouselProps> = ({
  heroArtists,
  loadingArtistMix,
  loadingArtistName,
  language,
  accentColor,
  focusIndex,
  handlePlayArtistMixDirect,
  handleOpenArtistMix,
}) => {
  const [heroIndex, setHeroIndex] = useState(0);
  const [isHeroPaused, setIsHeroPaused] = useState(false);

  useEffect(() => {
    setHeroIndex(focusIndex);
  }, [focusIndex]);

  useEffect(() => {
    if (heroArtists.length <= 1 || isHeroPaused) return;
    const timer = setInterval(() => {
      if (typeof document !== 'undefined' && document.hidden) return;
      setHeroIndex(prev => (prev + 1) % heroArtists.length);
    }, 12000);
    return () => clearInterval(timer);
  }, [heroArtists.length, isHeroPaused]);

  if (heroArtists.length === 0) return null;
  return (
    <>
        {heroArtists.length > 0 && (
          <div
            data-keep-dark="true"
            className="spytify-hero-banner relative w-full h-[212px] sm:h-[268px] md:h-[296px] rounded-2xl sm:rounded-3xl overflow-hidden border border-white/[0.08] bg-[#07070a]/80 backdrop-blur-2xl shadow-[0_20px_50px_rgba(0,0,0,0.65)] group select-none"
            onMouseEnter={() => setIsHeroPaused(true)}
            onMouseLeave={() => setIsHeroPaused(false)}
          >
            {heroArtists.map((artist, idx) => {
              const isActive = idx === (heroIndex % heroArtists.length);
              const isLoadingThis = loadingArtistMix && loadingArtistName === artist.artist;
              const cardPaletteHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];
  
              return (
                <div
                  key={artist.artist + idx}
                  className={`absolute inset-0 flex items-center justify-between p-3.5 sm:p-7 md:p-8 transition-opacity duration-500 ease-out will-change-[opacity] ${
                    isActive ? 'opacity-100 z-10 pointer-events-auto' : 'opacity-0 z-0 pointer-events-none'
                  }`}
                >
                  {/* Synchronized Smoky Obsidian Editorial Backdrop */}
                  <div className="absolute inset-0 overflow-hidden pointer-events-none">
                    <img
                      src={artist.avatar}
                      alt=""
                      aria-hidden="true"
                      referrerPolicy="no-referrer"
                      className={`spytify-hero-ambient-img w-full h-full object-cover saturate-125 blur-3xl pointer-events-none transition-all duration-1000 ease-in-out ${
                        isActive ? 'opacity-20 scale-125' : 'opacity-0 scale-105'
                      }`}
                    />
                    <div className="spytify-hero-scrim-primary absolute inset-0 bg-gradient-to-r from-[#050508]/95 via-[#07070a]/88 to-[#09090f]/78" />
                    <div className="spytify-hero-scrim-secondary absolute inset-0 bg-gradient-to-b from-white/[0.03] via-transparent to-[#050508]/90" />
                    <div
                      className="absolute inset-0"
                      style={{
                        background: `radial-gradient(circle at 84% 50%, ${cardPaletteHex}18 0%, transparent 48%)`,
                      }}
                    />
                    <div aria-hidden="true" className="spytify-hero-glass-sheen absolute inset-0 pointer-events-none" />
                  </div>
  
                  {/* Left Column: SPY MIX Editorial Metadata & Actions */}
                  <div
                    className={`relative z-10 flex-1 min-w-0 pr-3 sm:pr-6 flex flex-col justify-center space-y-1.5 sm:space-y-3.5 transition-all duration-700 ease-out ${
                      isActive ? 'opacity-100 translate-x-0' : 'opacity-0 -translate-x-3'
                    }`}
                  >
                    <div className="flex items-center gap-1.5 sm:gap-2 flex-wrap">
                      <span
                        className="spytify-hero-pill text-[9px] sm:text-[11px] font-black uppercase tracking-[0.12em] px-2.5 py-0.5 sm:px-3 sm:py-1 rounded-full flex items-center gap-1.5 shadow-sm bg-white/[0.08] backdrop-blur-md border border-white/[0.12] text-white/95"
                      >
                        <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: cardPaletteHex }} />
                        <span>{pickLang(language, {
                          vi: 'ARTIST MIX • Nghệ sĩ hay nghe',
                          en: 'ARTIST MIX • Top Artist',
                          ja: 'ARTIST MIX • よく聴くアーティスト',
                          zh: 'ARTIST MIX • 常听艺人',
                          ko: 'ARTIST MIX • 인기 아티스트',
                        })}</span>
                      </span>
                      <span className="spytify-hero-pill text-[9px] sm:text-xs font-mono font-bold px-2 py-0.5 rounded-full bg-white/[0.06] text-zinc-300 border border-white/[0.1]">
                        #{idx + 1}
                      </span>
                    </div>
  
                    <div className="min-w-0 w-full">
                      <h2
                        title={artist.artist}
                        className="spytify-hero-title text-xl sm:text-4xl md:text-5xl font-black text-white tracking-tight leading-[1.24] pt-0.5 pb-1.5 -mb-1 drop-shadow-xl truncate"
                      >
                        {artist.artist}
                      </h2>
                      <div className="spytify-hero-meta flex flex-col items-start sm:flex-row sm:items-center gap-0.5 sm:gap-3 mt-0.5 sm:mt-1.5 text-[11px] sm:text-sm text-zinc-200 font-medium min-w-0">
                        <span className="flex items-center gap-1 sm:gap-1.5 text-zinc-200 shrink-0 whitespace-nowrap">
                          <Headphones className="w-3 h-3 sm:w-3.5 sm:h-3.5 text-zinc-300 shrink-0" />
                          <strong className="text-white">{artist.count}</strong>{' '}
                          {pickLang(language, {
                            vi: 'lượt nghe gần đây',
                            en: 'recent plays',
                            ja: '回の最近の再生',
                            zh: '次近期播放',
                            ko: '회 최근 재생',
                          })}
                        </span>
                        {artist.topTrackTitle && (
                          <>
                            <span className="hidden sm:inline text-white/35 shrink-0">•</span>
                            <span
                              title={artist.topTrackTitle}
                              className="text-zinc-300/85 italic w-full sm:w-auto sm:flex-1 min-w-0 truncate leading-normal py-0.5"
                            >
                              {artist.topTrackTitle}
                            </span>
                          </>
                        )}
                      </div>
                    </div>
  
                    <div className="flex items-center gap-2 sm:gap-3 pt-1">
                      <button
                        type="button"
                        onClick={() => handlePlayArtistMixDirect(artist, cardPaletteHex)}
                        className="px-4 py-2 sm:px-5 sm:py-2.5 rounded-full font-extrabold text-xs sm:text-sm shadow-xl flex items-center gap-1.5 sm:gap-2 transition-all hover:scale-105 active:scale-95 cursor-pointer"
                        style={{
                          backgroundColor: accentColor,
                          color: getContrastTextColor(accentColor),
                        }}
                      >
                        {isLoadingThis ? (
                          <Loader2 className="w-3.5 h-3.5 sm:w-4 sm:h-4 animate-spin" />
                        ) : (
                          <Play className="w-3.5 h-3.5 sm:w-4 sm:h-4 fill-current ml-0.5" />
                        )}
                        <span>{pickLang(language, {
                          vi: 'Phát Album Mix',
                          en: 'Play Artist Mix',
                          ja: 'ミックスを再生',
                          zh: '播放艺人混音',
                          ko: '아티스트 믹스 재생',
                        })}</span>
                      </button>
  
                      <button
                        type="button"
                        onClick={() => handleOpenArtistMix(artist, cardPaletteHex)}
                        className="spytify-hero-secondary-btn hidden sm:inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-xs sm:text-sm font-semibold text-white/90 hover:text-white bg-white/[0.06] hover:bg-white/[0.12] border border-white/[0.12] backdrop-blur-md transition-all cursor-pointer"
                      >
                        <span>{pickLang(language, {
                          vi: 'Xem Mix',
                          en: 'View Mix',
                          ja: 'ミックスを見る',
                          zh: '查看混音',
                          ko: '믹스 보기',
                        })}</span>
                      </button>
                    </div>
                  </div>
  
                  {/* Right Column: Hero-Scale Square Artist Mix Poster Card + Synced Dots */}
                  <div
                    className={`relative z-10 flex flex-col items-center justify-center flex-shrink-0 pr-0.5 sm:pr-2 gap-2 transition-all duration-700 ease-out ${
                      isActive ? 'opacity-100 scale-100' : 'opacity-0 scale-95'
                    }`}
                  >
                    <div
                      data-keep-dark="true"
                      onClick={() => handleOpenArtistMix(artist, cardPaletteHex)}
                      className="spytify-hero-poster relative w-24 h-24 sm:w-44 sm:h-44 md:w-[196px] md:h-[196px] rounded-xl sm:rounded-2xl overflow-hidden shadow-[0_18px_42px_rgba(0,0,0,0.65)] ring-1 ring-white/15 bg-[#141414] group/card cursor-pointer"
                    >
                      <img
                        src={artist.avatar}
                        alt={artist.artist}
                        referrerPolicy="no-referrer"
                        onError={(e) => {
                          const target = e.currentTarget as HTMLImageElement;
                          target.onerror = null;
                          target.src = getOrResolveArtistAvatar(artist.artist);
                        }}
                        className="w-full h-full object-cover group-hover/card:scale-105 transition-transform duration-300"
                      />
                      <div className="absolute inset-0 bg-gradient-to-t from-black/55 via-transparent to-black/15 pointer-events-none" />
  
                      {/* Top-Left Colored Spytify Logo Badge */}
                      <span
                        className="absolute top-2 left-2 sm:top-2.5 sm:left-2.5 z-10 w-5 h-5 sm:w-6 sm:h-6 rounded-full flex items-center justify-center shadow-md"
                        style={{ backgroundColor: cardPaletteHex, color: '#0b0b10' }}
                      >
                        <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                      </span>
  
                      {/* Bottom Split Colored Title Ribbon */}
                      <div className="absolute inset-x-0 bottom-2 sm:bottom-3 z-10 flex items-stretch gap-1 sm:gap-1.5">
                        <span className="w-1.5 sm:w-2 shrink-0" style={{ backgroundColor: cardPaletteHex }} />
                        <div
                          className="flex-1 min-w-0 px-2 sm:px-2.5 py-0.5 sm:py-1 shadow-md"
                          style={{ backgroundColor: cardPaletteHex, color: '#0b0b10' }}
                        >
                          <p className="text-[10px] sm:text-xs md:text-sm font-black tracking-tight leading-tight truncate">
                            {artist.artist} Mix
                          </p>
                        </div>
                      </div>
                    </div>
  
                    {/* Centered Mini Dots Indicators synced with active card pastel palette */}
                    {heroArtists.length > 1 && (
                      <div className="spytify-hero-dots flex items-center justify-center gap-1 sm:gap-1.5 bg-[#07070a]/80 backdrop-blur-xl px-2 sm:px-2.5 py-0.5 sm:py-1 rounded-full border border-white/[0.1] shadow-lg">
                        {heroArtists.slice(0, 10).map((_, i) => {
                          const isDotActive = i === (heroIndex % heroArtists.length);
                          return (
                            <button
                              key={i}
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                setHeroIndex(i);
                              }}
                              className={`h-1.5 rounded-full transition-all cursor-pointer ${
                                isDotActive ? 'w-3.5 sm:w-5' : 'spytify-hero-dot-idle w-1 sm:w-1.5 bg-white/30 hover:bg-white/60'
                              }`}
                              style={{
                                backgroundColor: isDotActive ? cardPaletteHex : undefined,
                              }}
                              title={`Artist #${i + 1}`}
                            />
                          );
                        })}
                      </div>
                    )}
                  </div>
  
                  {/* Subtle Obsidian Hairline Accent Bottom Strip */}
                  <div
                    className="absolute inset-x-0 bottom-0 h-px pointer-events-none z-20"
                    style={{
                      background: `linear-gradient(90deg, transparent 0%, ${cardPaletteHex}55 50%, transparent 100%)`,
                    }}
                  />
                </div>
              );
            })}
          </div>
        )}
    </>
  );
};

export const HeroCarousel = React.memo(HeroCarouselInner);
HeroCarousel.displayName = 'HeroCarousel';
