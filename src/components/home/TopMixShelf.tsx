import React from 'react';
import { Loader2, Play, Radio } from 'lucide-react';
import { SpyJamIcon } from '../Icons';
import { LanguageCode, getTranslation, pickLang } from '../../locales/i18n';
import { applyCoverAutoZoom, getContrastTextColor, optimizeThumbnailUrl } from '../../utils/trackUtils';
import { getOrResolveArtistAvatar, RecentArtistItem } from '../../utils/artistAvatars';
import { RADIO_CARD_PALETTES } from './homeData';

interface TopMixShelfProps {
  recentArtists: RecentArtistItem[];
  scrollRef: React.RefObject<HTMLDivElement | null>;
  renderHoverArrows: () => React.ReactNode;
  loadingArtistMix: boolean;
  loadingArtistName: string;
  language: LanguageCode;
  accentColor: string;
  onOpenCombinedMix: (artist: RecentArtistItem, companions: RecentArtistItem[], palette: string) => void;
  onPlayCombinedMixDirect: (artist: RecentArtistItem, companions: RecentArtistItem[], palette: string) => void;
}

const TopMixShelfInner: React.FC<TopMixShelfProps> = ({
  recentArtists,
  scrollRef,
  renderHoverArrows,
  loadingArtistMix,
  loadingArtistName,
  language,
  accentColor,
  onOpenCombinedMix,
  onPlayCombinedMixDirect,
}) => {
  return (
    <>
      {recentArtists.length > 0 && (
        <div className="space-y-3.5">
          <div className="flex items-center justify-between pb-1">
            <div className="flex items-center gap-2">
              <Radio className="w-4 h-4" style={{ color: accentColor }} />
              <h2 className="text-base sm:text-lg font-black text-white tracking-tight">
                Your top mix
              </h2>
            </div>
            <span className="text-xs text-[#777] font-mono">
              {pickLang(language, {
                vi: 'Mix kết hợp nhiều nghệ sĩ',
                en: 'Multi-artist blended mixes',
                ja: '複数アーティストミックス',
                zh: '多位艺人融合混音',
                ko: '다중 아티스트 블렌드 믹스',
              })}
            </span>
          </div>

          <div className="relative group/shelf">
            {renderHoverArrows()}
            <div
              ref={scrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3 overflow-x-auto hover-scrollbar py-1"
            >
            {recentArtists.map((artistItem, idx) => {
              const isLoadingThis = loadingArtistMix && loadingArtistName === artistItem.artist;
              const bgHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];
              const otherArtists = recentArtists.filter((_, i) => i !== idx);
              const companionPool = otherArtists.length > 0 ? otherArtists : recentArtists;
              const companionLeft = companionPool[idx % companionPool.length] || artistItem;
              const companionRight = companionPool[(idx + 1) % companionPool.length] || artistItem;
              const companionThird = companionPool[(idx + 2) % companionPool.length];
              const cardCompanions = [companionLeft, companionRight];
              const withNames = [companionLeft.artist, companionRight.artist, companionThird?.artist]
                .filter((name, i, arr) => Boolean(name) && name !== artistItem.artist && arr.indexOf(name) === i)
                .slice(0, 3)
                .join(', ');

              return (
                <div
                  key={artistItem.artist + idx}
                  onClick={() => onOpenCombinedMix(artistItem, cardCompanions, bgHex)}
                  className="group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] border border-transparent transition-all flex flex-col cursor-pointer relative"
                >
                  {/* Spotify Popular Radio Artwork Canvas */}
                  <div
                    data-keep-dark="true"
                    style={{ backgroundColor: bgHex, color: '#0d0d12' }}
                    className="relative w-full aspect-square rounded-xl overflow-hidden p-3 flex flex-col justify-between shadow-md"
                  >
                    {/* Top Row: Brand Pill + RADIO Label */}
                    <div className="relative z-10 flex items-center justify-between gap-2">
                      <span
                        className="w-5 h-5 rounded-full flex items-center justify-center shadow-sm"
                        style={{ backgroundColor: '#0d0d12', color: '#ffffff' }}
                      >
                        <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#ffffff' }} />
                      </span>
                      <span
                        className="text-[10px] font-black tracking-[0.14em] uppercase"
                        style={{ color: '#0d0d12' }}
                      >
                        SPY MIX
                      </span>
                    </div>

                    {/* Center 3-Circle Overlapping Artist Portraits */}
                    <div className="relative flex-1 flex items-center justify-center my-1">
                      <div className="absolute -left-5 w-[50%] aspect-square rounded-full overflow-hidden shadow-md ring-2 ring-black/15 brightness-90">
                        <img loading="lazy" decoding="async"
                          src={companionLeft.avatar}
                          alt={companionLeft.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(companionLeft.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>

                      <div className="absolute -right-5 w-[50%] aspect-square rounded-full overflow-hidden shadow-md ring-2 ring-black/15 brightness-90">
                        <img loading="lazy" decoding="async"
                          src={companionRight.avatar}
                          alt={companionRight.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(companionRight.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>

                      <div className="relative z-10 w-[62%] aspect-square rounded-full overflow-hidden shadow-[0_8px_22px_rgba(0,0,0,0.42)] ring-2 ring-black/20 group-hover:scale-105 transition-transform duration-300">
                        <img loading="lazy" decoding="async"
                          src={artistItem.avatar}
                          alt={artistItem.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(artistItem.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>
                    </div>

                    {/* Bottom Row: Bold Mix Title Strip */}
                    <div className="relative z-10 flex items-end justify-between gap-2">
                      <p
                        className="text-[13px] sm:text-sm font-black tracking-tight leading-tight truncate px-2 py-0.5 rounded-r-md border-l-4"
                        style={{
                          backgroundColor: 'rgba(13, 13, 18, 0.86)',
                          borderLeftColor: '#ffffff',
                          color: '#ffffff',
                        }}
                        title={`${artistItem.artist} Mix`}
                      >
                        {artistItem.artist} Mix
                      </p>
                    </div>

                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onPlayCombinedMixDirect(artistItem, cardCompanions, bgHex);
                      }}
                      className="absolute right-2.5 bottom-2.5 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                      title={getTranslation(language, 'home.playAllMix')}
                    >
                      {isLoadingThis ? (
                        <Loader2 className="w-4 h-4 animate-spin" />
                      ) : (
                        <Play className="w-4 h-4 fill-current ml-0.5" />
                      )}
                    </button>
                  </div>

                  {/* Below Canvas: Multi-Artist Caption */}
                  <p className="mt-2 px-0.5 text-xs text-zinc-400 line-clamp-2 leading-snug">
                    {withNames
                      ? pickLang(language, {
                          vi: `${artistItem.artist}, ${withNames} và hơn thế nữa`,
                          en: `${artistItem.artist}, ${withNames} and more`,
                          ja: `${artistItem.artist}、${withNames} ほか`,
                          zh: `${artistItem.artist}、${withNames} 等更多`,
                          ko: `${artistItem.artist}, ${withNames} 외 다수`,
                        })
                      : artistItem.topTrackTitle || pickLang(language, {
                          vi: 'Mix kết hợp nhiều nghệ sĩ',
                          en: 'Multi-artist mix',
                          ja: 'マルチアーティストミックス',
                          zh: '多位艺人混音',
                          ko: '멀티 아티스트 믹스',
                        })}
                  </p>
                </div>
              );
            })}
            </div>
          </div>
        </div>
      )}
    </>
  );
};

export const TopMixShelf = React.memo(TopMixShelfInner);
TopMixShelf.displayName = 'TopMixShelf';
