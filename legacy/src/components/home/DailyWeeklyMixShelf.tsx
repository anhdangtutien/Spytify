import React from 'react';
import { Play, Shuffle, ListMusic, ChevronRight, Plus, Check, Disc, Calendar } from 'lucide-react';
import { LanguageCode, pickLang } from '../../locales/i18n';
import { getContrastTextColor, handleImageError, optimizeThumbnailUrl } from '../../utils/trackUtils';
import { getOrResolveArtistAvatar } from '../../utils/artistAvatars';
import { SpyJamIcon } from '../Icons';
import type { User, ArtistMix, SearchResult, Track } from '../../types';
import type { WeeklyMixAlbum } from '../../utils/weeklyMix';

interface DailyWeeklyMixShelfProps {
  mixes: WeeklyMixAlbum[];
  seriesLabel: string;
  language: LanguageCode;
  accentColor: string;
  currentUser?: User | null;
  loading: boolean;
  onPlayArtistMix?: (mix: ArtistMix, startTrackOrIndex?: SearchResult | number) => void;
  onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) => void;
  setActiveArtistMix: (mix: ArtistMix | null) => void;
  renderHoverArrows: () => React.ReactNode;
}

const DailyWeeklyMixShelfInner: React.FC<DailyWeeklyMixShelfProps> = ({
  mixes,
  seriesLabel,
  language,
  accentColor,
  currentUser,
  loading,
  onPlayArtistMix,
  onPlaySearchResult,
  setActiveArtistMix,
  renderHoverArrows,
}) => {
    if (mixes.length === 0) return null;
    return (
      <div className="space-y-3.5 pt-2">
        <div className="flex flex-wrap items-end justify-between gap-2 pb-1">
          <div>
            <p className="text-[11px] font-medium text-zinc-400 tracking-wide">
              {pickLang(language, {
                vi: 'Dành riêng cho',
                en: 'Made For',
                ja: 'あなたへのおすすめ',
                zh: '专为打造',
                ko: '회원님을 위한 추천',
              })}
            </p>
            <div className="flex items-center gap-2.5 mt-0.5 flex-wrap">
              <h2 className="text-lg sm:text-xl font-black text-white tracking-tight">
                {currentUser?.display_name || currentUser?.username || pickLang(language, {
                  vi: 'Bạn',
                  en: 'You',
                  ja: 'あなた',
                  zh: '你',
                  ko: '회원님',
                })}
              </h2>
              <span
                className="inline-flex items-center gap-1 text-[10px] font-mono font-bold uppercase px-2 py-0.5 rounded-full border"
                style={{
                  color: accentColor,
                  backgroundColor: `${accentColor}15`,
                  borderColor: `${accentColor}35`,
                }}
              >
                <Disc className="w-3 h-3" />
                <span>{seriesLabel}</span>
              </span>
            </div>
          </div>
          <span className="text-xs text-[#777] font-mono flex items-center gap-1.5 pb-0.5">
            <Calendar className="w-3.5 h-3.5" />
            <span>{mixes[0].weekLabel}</span>
          </span>
        </div>

        <div className="relative group/shelf">
          {renderHoverArrows()}
          <div className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1">
            {mixes.map((mix) => {
            const posterSrc = mix.heroCover || mix.cover_art || mix.mosaicCovers[0] || '';
            return (
              <div
                key={mix.id}
                onClick={() => setActiveArtistMix(mix)}
                className="group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] transition-all flex flex-col cursor-pointer"
              >
                {/* Editorial Poster Artwork Canvas */}
                <div
                  data-keep-dark="true"
                  className="relative aspect-square w-full rounded-xl overflow-hidden bg-[#141414] shadow-md"
                >
                  {posterSrc ? (
                    <img
                      src={optimizeThumbnailUrl(posterSrc) || posterSrc}
                      alt={mix.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e)}
                      loading="lazy"
                      className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-500"
                    />
                  ) : (
                    <div className="w-full h-full flex items-center justify-center text-zinc-600">
                      <Disc className="w-12 h-12" />
                    </div>
                  )}

                  {/* Subtle Contrast Scrim */}
                  <div className="absolute inset-0 bg-gradient-to-t from-black/75 via-black/15 to-black/20" />

                  {/* Top-Left Brand Audio Badge */}
                  <span
                    className="absolute top-2.5 left-2.5 z-10 w-5 h-5 rounded-full flex items-center justify-center shadow-sm"
                    style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                  >
                    <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                  </span>

                  {/* Bottom Editorial Label + Mix Number Strip */}
                  <div className="absolute inset-x-2.5 bottom-3 flex items-end justify-between gap-1.5 z-10">
                    <span
                      className="px-2 py-0.5 rounded-md text-[11px] sm:text-xs font-black tracking-tight shadow-sm whitespace-nowrap"
                      style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                    >
                      {seriesLabel}
                    </span>
                    <span
                      className="px-2 py-0.5 rounded-md text-base sm:text-lg font-black font-mono leading-none tracking-tight shadow-sm"
                      style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                    >
                      {mix.mixNumber}
                    </span>
                  </div>

                  {/* Sleek Signature Accent Strip */}
                  <div
                    className="absolute inset-x-0 bottom-0 h-1 z-10"
                    style={{ backgroundColor: mix.accentHex }}
                  />

                  {/* Floating Hover Play Button */}
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      if (onPlayArtistMix) {
                        onPlayArtistMix(mix, 0);
                      } else if (mix.tracks.length > 0) {
                        onPlaySearchResult(mix.tracks[0], mix.tracks);
                      }
                    }}
                    className="absolute right-2.5 bottom-12 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                    style={{
                      backgroundColor: accentColor,
                      color: getContrastTextColor(accentColor),
                    }}
                    title={pickLang(language, {
                      vi: `Phát ${mix.title}`,
                      en: `Play ${mix.title}`,
                      ja: `${mix.title} を再生`,
                      zh: `播放 ${mix.title}`,
                      ko: `${mix.title} 재생`,
                    })}
                  >
                    <Play className="w-4 h-4 fill-current ml-0.5" />
                  </button>
                </div>

                {/* Below Poster: Top Artists Caption & Mix Vibe */}
                <p className="mt-2 px-0.5 text-xs text-zinc-400 line-clamp-2 leading-snug">
                  {mix.artistsCaption}
                </p>
                <p className="px-0.5 text-[11px] text-zinc-500 font-mono mt-0.5 truncate">
                  {mix.subtitle} • {mix.track_count} {pickLang(language, {
                    vi: 'bài',
                    en: 'tracks',
                    ja: '曲',
                    zh: '首',
                    ko: '곡',
                  })}
                </p>
              </div>
            );
            })}
          </div>
        </div>
      </div>
    );
  };

export const DailyWeeklyMixShelf = React.memo(DailyWeeklyMixShelfInner);
DailyWeeklyMixShelf.displayName = 'DailyWeeklyMixShelf';
