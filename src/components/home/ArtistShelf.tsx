import React from 'react';
import { Headphones, Loader2, Play } from 'lucide-react';
import { SpyJamIcon } from '../Icons';
import { LanguageCode, getTranslation, pickLang } from '../../locales/i18n';
import { applyCoverAutoZoom, getContrastTextColor, optimizeThumbnailUrl } from '../../utils/trackUtils';
import { getOrResolveArtistAvatar, RecentArtistItem } from '../../utils/artistAvatars';
import { User } from '../../types';
import { RADIO_CARD_PALETTES } from './homeData';

interface ArtistShelfProps {
  recentArtists: RecentArtistItem[];
  heroIndex: number;
  onSelectIndex: (idx: number) => void;
  scrollRef: React.RefObject<HTMLDivElement | null>;
  renderHoverArrows: () => React.ReactNode;
  loadingArtistMix: boolean;
  loadingArtistName: string;
  artistTrackPreviews: Map<string, string[]>;
  language: LanguageCode;
  accentColor: string;
  currentUser?: User | null;
  onOpenArtistMix: (artist: RecentArtistItem, palette: string) => void;
  onPlayArtistMixDirect: (artist: RecentArtistItem, palette: string) => void;
}

const ArtistShelfInner: React.FC<ArtistShelfProps> = ({
  recentArtists,
  heroIndex,
  onSelectIndex,
  scrollRef,
  renderHoverArrows,
  loadingArtistMix,
  loadingArtistName,
  artistTrackPreviews,
  language,
  accentColor,
  currentUser,
  onOpenArtistMix,
  onPlayArtistMixDirect,
}) => {
  return (
    <>
      {/* ─── VÙNG 1: NGHỆ SĨ BẠN HAY NGHE (ĐƠN NGHỆ SĨ) ───────────────────── */}
      {recentArtists.length > 0 && (
        <div className="space-y-3.5">
          <div className="flex items-center justify-between pb-1">
            <div className="flex items-center gap-2">
              <Headphones className="w-4 h-4" style={{ color: accentColor }} />
              <h2 className="text-base sm:text-lg font-black text-white tracking-tight">
                {getTranslation(language, 'home.recentArtists')}
              </h2>
            </div>
            <span className="text-xs text-[#777] font-mono">
              {currentUser?.username ? `@${currentUser.username}` : getTranslation(language, 'home.tasteRecommendations')}
            </span>
          </div>

          <div className="relative group/shelf">
            {renderHoverArrows()}
            <div
              ref={scrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
            >
            {recentArtists.map((artistItem, idx) => {
              const isLoadingThis = loadingArtistMix && loadingArtistName === artistItem.artist;
              const isSelected = idx === (heroIndex % recentArtists.length);
              const cardAccentHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];
              const previewSongs = artistTrackPreviews.get(artistItem.artist.trim().toLowerCase()) || [];
              const mixDescription =
                previewSongs.length > 0
                  ? `${previewSongs.join(', ')}${
                      previewSongs.length >= 2
                        ? pickLang(language, {
                            vi: ' và nhiều hơn',
                            en: ' and more',
                            ja: ' ほか',
                            zh: ' 等更多',
                            ko: ' 외 다수',
                          })
                        : ''
                    }`
                  : artistItem.count > 0
                    ? pickLang(language, {
                        vi: `Tuyển tập hay nhất của ${artistItem.artist} • ${artistItem.count} lượt nghe`,
                        en: `Best of ${artistItem.artist} • ${artistItem.count} plays`,
                        ja: `${artistItem.artist} のベスト • ${artistItem.count} 回再生`,
                        zh: `${artistItem.artist} 精选 • ${artistItem.count} 次播放`,
                        ko: `${artistItem.artist} 베스트 • ${artistItem.count} 회 재생`,
                      })
                    : pickLang(language, {
                        vi: `Tuyển tập nhạc chọn lọc của ${artistItem.artist}`,
                        en: `Curated mix featuring ${artistItem.artist}`,
                        ja: `${artistItem.artist} の厳選ミックス`,
                        zh: `${artistItem.artist} 精选合辑`,
                        ko: `${artistItem.artist} 맞춤 믹스`,
                      });
              return (
                <div
                  key={`solo-${artistItem.artist}-${idx}`}
                  onClick={() => {
                    onSelectIndex(idx);
                    onOpenArtistMix(artistItem, cardAccentHex);
                  }}
                  className={`group w-[172px] sm:w-[186px] md:w-[196px] flex-shrink-0 p-2.5 rounded-2xl transition-all duration-200 hover:-translate-y-0.5 flex flex-col cursor-pointer ${
                    isSelected
                      ? 'bg-white/[0.06]'
                      : 'bg-transparent hover:bg-white/[0.06]'
                  }`}
                >
                  <div
                    data-keep-dark="true"
                    className="relative w-full aspect-square rounded-xl overflow-hidden shadow-lg ring-1 ring-white/10 bg-[#141414]"
                  >
                    <img
                      src={optimizeThumbnailUrl(artistItem.avatar, undefined, 'card')}
                      alt={artistItem.artist}
                      loading="lazy"
                      decoding="async"
                      referrerPolicy="no-referrer"
                      onLoad={applyCoverAutoZoom}
                      onError={(e) => {
                        const target = e.currentTarget as HTMLImageElement;
                        target.onerror = null;
                        target.src = getOrResolveArtistAvatar(artistItem.artist);
                      }}
                      className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-300"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-black/50 via-transparent to-black/15 pointer-events-none" />

                    {/* Top-Left Colored Spytify Logo Badge */}
                    <span
                      className="absolute top-2.5 left-2.5 z-10 w-5 h-5 sm:w-6 sm:h-6 rounded-full flex items-center justify-center shadow-md"
                      style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                    >
                      <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                    </span>

                    {/* Bottom Split Colored Title Ribbon */}
                    <div className="absolute inset-x-0 bottom-2.5 z-10 flex items-stretch gap-1.5">
                      <span className="w-1.5 shrink-0" style={{ backgroundColor: cardAccentHex }} />
                      <div
                        className="flex-1 min-w-0 px-2 py-1 shadow-md"
                        style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                      >
                        <p className="text-[13px] sm:text-sm font-black tracking-tight leading-tight truncate">
                          {artistItem.artist} Mix
                        </p>
                      </div>
                    </div>

                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onPlayArtistMixDirect(artistItem, cardAccentHex);
                      }}
                      className="absolute right-2 bottom-11 z-20 w-9 h-9 rounded-full flex items-center justify-center shadow-[0_8px_20px_rgba(0,0,0,0.6)] opacity-0 translate-y-1.5 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                      title={getTranslation(language, 'home.playAllMix')}
                    >
                      {isLoadingThis ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                      )}
                    </button>
                  </div>
                  <p
                    className="mt-2.5 px-0.5 text-xs leading-snug text-zinc-400 line-clamp-2 group-hover:text-zinc-300 transition-colors"
                    title={mixDescription}
                  >
                    {mixDescription}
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

export const ArtistShelf = React.memo(ArtistShelfInner);
ArtistShelf.displayName = 'ArtistShelf';
