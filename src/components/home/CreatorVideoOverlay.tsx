import React from 'react';
import { Loader2, Play, Plus, X, RefreshCw, Radio } from 'lucide-react';
import { YoutubeIcon, SpyJamIcon } from '../Icons';
import { LanguageCode, getTranslation, pickLang } from '../../locales/i18n';
import { getOrResolveArtistAvatar } from '../../utils/artistAvatars';
import { getContrastTextColor, optimizeThumbnailUrl } from '../../utils/trackUtils';
import { formatCreatorPublished, optimizeCreatorAvatar } from './homeData';
import type { CreatorSuggestion, CreatorVideo, CreatorLiveVideo } from './homeData';
import type { SearchResult } from '../../types';

interface CreatorVideoOverlayProps {
  activeCreator: CreatorSuggestion | null;
  creatorVideos: CreatorVideo[];
  creatorLive: CreatorLiveVideo | null;
  creatorLoading: boolean;
  creatorError: string | null;
  loading: boolean;
  creatorAvatars: Record<string, string>;
  setActiveCreator: (creator: CreatorSuggestion | null) => void;
  language: LanguageCode;
  accentColor: string;
  onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) => void;
  recordCreatorView: (handle: string) => void;
}

const CreatorVideoOverlayInner: React.FC<CreatorVideoOverlayProps> = ({
  activeCreator,
  creatorVideos,
  creatorLive,
  creatorLoading,
  creatorError,
  loading,
  creatorAvatars,
  setActiveCreator,
  language,
  accentColor,
  onPlaySearchResult,
  recordCreatorView,
}) => {
  return (
    <>
        {activeCreator && (
          <div
            data-keep-dark="true"
            onClick={() => setActiveCreator(null)}
            className="fixed inset-0 z-[170] flex items-center justify-center bg-black/80 p-3 backdrop-blur-xl sm:p-6"
          >
            <div
              onClick={e => e.stopPropagation()}
              className="relative flex max-h-[88vh] w-full max-w-6xl flex-col overflow-hidden rounded-3xl border border-white/[0.1] bg-[#09090e]/95 shadow-[0_28px_80px_rgba(0,0,0,0.85)]"
            >
              {/* Ambient Header Banner */}
              <div className="relative overflow-hidden border-b border-white/[0.08] px-5 py-5 sm:px-7 sm:py-6 shrink-0">
                {creatorAvatars[activeCreator.handle] && (
                  <img loading="lazy" decoding="async"
                    src={optimizeCreatorAvatar(creatorAvatars[activeCreator.handle])}
                    alt=""
                    aria-hidden="true"
                    referrerPolicy="no-referrer"
                    className="pointer-events-none absolute inset-0 h-full w-full scale-125 object-cover opacity-20 blur-3xl saturate-125"
                  />
                )}
                <div
                  aria-hidden="true"
                  className="pointer-events-none absolute inset-0"
                  style={{
                    background: `radial-gradient(ellipse 60% 100% at 10% 0%, ${activeCreator.color}30, transparent 70%), linear-gradient(180deg, rgba(9,9,14,0.45), rgba(9,9,14,0.92))`,
                  }}
                />
                <div className="relative flex flex-wrap items-center justify-between gap-4">
                  <div className="flex items-center gap-4 min-w-0">
                    <span
                      className="relative flex h-16 w-16 shrink-0 items-center justify-center overflow-hidden rounded-2xl text-xl font-black text-white shadow-xl ring-2 ring-white/15"
                      style={{ background: `linear-gradient(135deg, ${activeCreator.color}, #14141c)` }}
                    >
                      <span className="absolute inset-0 flex items-center justify-center">
                        {activeCreator.name.slice(0, 1).toUpperCase()}
                      </span>
                      {creatorAvatars[activeCreator.handle] && (
                        <img loading="lazy" decoding="async"
                          src={optimizeCreatorAvatar(creatorAvatars[activeCreator.handle])}
                          alt={activeCreator.name}
                          referrerPolicy="no-referrer"
                          className="relative z-[1] h-full w-full object-cover"
                          onError={e => {
                            e.currentTarget.style.display = 'none';
                          }}
                        />
                      )}
                    </span>
                    <div className="min-w-0">
                      <div className="flex items-center gap-2 flex-wrap">
                        <h2 className="truncate text-xl sm:text-2xl font-black tracking-tight text-white">
                          {activeCreator.name}
                        </h2>
                        {(creatorLive || creatorVideos.some(v => v.is_live)) && (
                          <span className="inline-flex items-center gap-1 rounded-full bg-[#ff0033] px-2 py-0.5 text-[9.5px] font-extrabold uppercase tracking-wider text-white shadow">
                            <span className="h-1.5 w-1.5 rounded-full bg-white animate-pulse" />
                            LIVE
                          </span>
                        )}
                      </div>
                      <div className="mt-1.5 flex items-center gap-2 flex-wrap text-xs text-zinc-400">
                        <span className="inline-flex items-center gap-1.5 rounded-full bg-white/[0.06] border border-white/[0.08] px-2.5 py-0.5 text-[11px] font-medium text-zinc-200">
                          <YoutubeIcon className="h-3 w-3 shrink-0 text-[#ff4d5e]" />
                          {activeCreator.tag}
                        </span>
                        <span className="truncate font-mono text-[11px] text-zinc-500">
                          {activeCreator.handle.startsWith('@') ? activeCreator.handle : `@${activeCreator.handle}`}
                        </span>
                        {creatorVideos.length > 0 && (
                          <>
                            <span className="text-zinc-600">•</span>
                            <span className="text-[11px] text-zinc-400">
                              {creatorVideos.length} video
                            </span>
                          </>
                        )}
                      </div>
                    </div>
                  </div>
  
                  <div className="flex items-center gap-2 shrink-0">
                    {(creatorLive || creatorVideos.length > 0) && (
                      <button
                        type="button"
                        onClick={() => {
                          const list: SearchResult[] = [
                            ...(creatorLive && !creatorVideos.some(v => v.video_id === creatorLive.video_id)
                              ? [{
                                  title: creatorLive.title || activeCreator.name,
                                  artist: activeCreator.name,
                                  album: 'YouTube',
                                  duration_secs: 0,
                                  source: 'youtube' as const,
                                  url_or_id: creatorLive.video_id,
                                  thumbnail: creatorLive.thumbnail,
                                  is_live: true,
                                }]
                              : []),
                            ...creatorVideos.map((item): SearchResult => ({
                              title: item.title,
                              artist: activeCreator.name,
                              album: 'YouTube',
                              duration_secs: 0,
                              source: 'youtube',
                              url_or_id: item.video_id,
                              thumbnail: item.thumbnail,
                              is_live: Boolean(item.is_live),
                            })),
                          ];
                          if (list[0]) {
                            onPlaySearchResult(list[0], list);
                            setActiveCreator(null);
                          }
                        }}
                        className="inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-xs font-bold shadow-lg transition-transform hover:scale-[1.03] active:scale-[0.97] cursor-pointer"
                        style={{
                          backgroundColor: accentColor,
                          color: getContrastTextColor(accentColor),
                          boxShadow: `0 6px 20px ${accentColor}38`,
                        }}
                      >
                        <Play className="h-3.5 w-3.5 fill-current" />
                        {pickLang(language, {
                          vi: creatorLive ? 'Xem Live' : 'Phát mới nhất',
                          en: creatorLive ? 'Watch Live' : 'Play latest',
                          ja: creatorLive ? 'ライブ視聴' : '最新を再生',
                          zh: creatorLive ? '观看直播' : '播放最新',
                          ko: creatorLive ? '라이브 보기' : '최신 재생',
                        })}
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => setActiveCreator({ ...activeCreator })}
                      disabled={creatorLoading}
                      className="flex h-9 w-9 items-center justify-center rounded-full border border-white/[0.1] bg-white/[0.05] text-zinc-300 transition-colors hover:bg-white/[0.12] hover:text-white cursor-pointer disabled:opacity-40"
                      title={pickLang(language, { vi: 'Làm mới', en: 'Refresh', ja: '更新', zh: '刷新', ko: '새로고침' })}
                    >
                      <RefreshCw className={`h-3.5 w-3.5 ${creatorLoading ? 'animate-spin' : ''}`} />
                    </button>
                    <button
                      type="button"
                      onClick={() => setActiveCreator(null)}
                      className="flex h-9 w-9 items-center justify-center rounded-full border border-white/[0.1] bg-white/[0.05] text-zinc-300 transition-colors hover:bg-white/[0.14] hover:text-white cursor-pointer"
                      aria-label="Close"
                    >
                      <X className="h-4 w-4" />
                    </button>
                  </div>
                </div>
              </div>
  
              {/* Scrollable Body */}
              <div className="flex-1 overflow-y-auto px-5 py-5 sm:px-7 space-y-5">
                {creatorLive && !creatorVideos.some(v => v.video_id === creatorLive.video_id) && (
                  <button
                    type="button"
                    onClick={() => {
                      const liveItem: SearchResult = {
                        title: creatorLive.title || activeCreator.name,
                        artist: activeCreator.name,
                        album: 'YouTube',
                        duration_secs: 0,
                        source: 'youtube',
                        url_or_id: creatorLive.video_id,
                        thumbnail: creatorLive.thumbnail,
                        is_live: true,
                      };
                      const results: SearchResult[] = [
                        liveItem,
                        ...creatorVideos.map((item): SearchResult => ({
                          title: item.title,
                          artist: activeCreator.name,
                          album: 'YouTube',
                          duration_secs: 0,
                          source: 'youtube',
                          url_or_id: item.video_id,
                          thumbnail: item.thumbnail,
                          is_live: Boolean(item.is_live),
                        })),
                      ];
                      onPlaySearchResult(liveItem, results);
                      setActiveCreator(null);
                    }}
                    className="group flex w-full items-center gap-4 rounded-2xl border border-[#ff0033]/35 bg-gradient-to-r from-[#ff0033]/[0.12] via-[#ff0033]/[0.05] to-white/[0.02] p-3 text-left transition-all hover:border-[#ff0033]/60 hover:bg-[#ff0033]/[0.14] cursor-pointer"
                  >
                    <div className="relative aspect-video w-40 shrink-0 overflow-hidden rounded-xl bg-black ring-1 ring-white/10 sm:w-56">
                      <img loading="lazy" decoding="async"
                        src={creatorLive.thumbnail}
                        alt={creatorLive.title}
                        referrerPolicy="no-referrer"
                        className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                      />
                      <span className="absolute left-2 top-2 flex items-center gap-1 rounded-md bg-[#ff0033] px-1.5 py-0.5 text-[9px] font-extrabold uppercase tracking-wider text-white shadow">
                        <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-white" />
                        LIVE
                      </span>
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-wider text-[#ff5c7a]">
                        <Radio className="h-3.5 w-3.5" />
                        {pickLang(language, {
                          vi: 'Đang phát trực tiếp',
                          en: 'Live now',
                          ja: 'ライブ配信中',
                          zh: '正在直播',
                          ko: '라이브 방송 중',
                        })}
                      </p>
                      <p className="mt-1 line-clamp-2 text-sm sm:text-base font-bold text-white">
                        {creatorLive.title || activeCreator.name}
                      </p>
                      <p className="mt-1 truncate text-xs text-zinc-400">{activeCreator.name}</p>
                    </div>
                    <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-[#ff0033] text-white shadow-xl shadow-[#ff0033]/30 transition-transform group-hover:scale-105">
                      <Play className="ml-0.5 h-4 w-4 fill-current" />
                    </span>
                  </button>
                )}
  
                {creatorLoading ? (
                  <div className="flex min-h-[240px] flex-col items-center justify-center gap-3 text-zinc-400">
                    <Loader2 className="h-7 w-7 animate-spin" style={{ color: accentColor }} />
                    <p className="text-xs font-medium">{pickLang(language, { vi: 'Đang tải video & live...', en: 'Loading videos & live streams...', ja: '動画を読み込み中...', zh: '正在加载视频...', ko: '영상을 불러오는 중...' })}</p>
                  </div>
                ) : creatorError && !creatorLive ? (
                  <div className="flex min-h-[240px] flex-col items-center justify-center gap-3 px-4 text-center">
                    <YoutubeIcon className="h-9 w-9 text-zinc-600" />
                    <p className="text-sm font-semibold text-zinc-200">{pickLang(language, { vi: 'Không tải được video của kênh này.', en: 'Could not load this channel.', ja: 'このチャンネルを読み込めません。', zh: '无法加载此频道。', ko: '이 채널을 불러올 수 없습니다.' })}</p>
                    <p className="max-w-md text-[11px] text-zinc-500">{creatorError}</p>
                    <button
                      type="button"
                      onClick={() => setActiveCreator({ ...activeCreator })}
                      className="mt-1 inline-flex items-center gap-1.5 rounded-full border border-white/15 bg-white/[0.06] px-4 py-1.5 text-xs font-semibold text-white transition-colors hover:bg-white/12 cursor-pointer"
                    >
                      <RefreshCw className="h-3.5 w-3.5" />
                      {pickLang(language, { vi: 'Thử lại', en: 'Retry', ja: '再試行', zh: '重试', ko: '다시 시도' })}
                    </button>
                  </div>
                ) : creatorVideos.length === 0 ? (
                  <div className="flex min-h-[200px] items-center justify-center text-sm text-zinc-500">
                    {pickLang(language, { vi: 'Chưa có video công khai.', en: 'No public videos yet.', ja: '公開動画がありません。', zh: '暂无公开视频。', ko: '공개 영상이 없습니다.' })}
                  </div>
                ) : (
                  <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
                    {creatorVideos.map((video, index) => (
                      <button
                        key={video.video_id}
                        type="button"
                        onClick={() => {
                          const results: SearchResult[] = creatorVideos.map(item => ({
                            title: item.title,
                            artist: activeCreator.name,
                            album: 'YouTube',
                            duration_secs: 0,
                            source: 'youtube',
                            url_or_id: item.video_id,
                            thumbnail: item.thumbnail,
                            is_live: Boolean(item.is_live),
                          }));
                          onPlaySearchResult(results[index], results);
                          setActiveCreator(null);
                        }}
                        className="group flex flex-col rounded-2xl border border-white/[0.06] bg-white/[0.025] p-2.5 text-left transition-all duration-200 hover:-translate-y-0.5 hover:border-white/[0.15] hover:bg-white/[0.06] hover:shadow-xl hover:shadow-black/50 cursor-pointer"
                      >
                        <div className="relative aspect-video w-full overflow-hidden rounded-xl bg-[#141414] ring-1 ring-white/[0.08]">
                          <img
                            src={video.thumbnail}
                            alt={video.title}
                            referrerPolicy="no-referrer"
                            loading="lazy"
                            decoding="async"
                            className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                          />
                          <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/65 via-transparent to-transparent opacity-60 transition-opacity group-hover:opacity-90" />
                          <span
                            className="absolute right-2 bottom-2 flex h-9 w-9 translate-y-1.5 items-center justify-center rounded-full opacity-0 shadow-xl transition-all duration-200 group-hover:translate-y-0 group-hover:opacity-100"
                            style={{
                              backgroundColor: video.is_live ? '#ff0033' : accentColor,
                              color: video.is_live ? '#ffffff' : getContrastTextColor(accentColor),
                            }}
                          >
                            <Play className="ml-0.5 h-4 w-4 fill-current" />
                          </span>
                          {video.is_live ? (
                            <span className="absolute top-2 left-2 inline-flex items-center gap-1 rounded-md bg-[#ff0033] px-1.5 py-0.5 text-[9.5px] font-extrabold uppercase tracking-wider text-white shadow-md">
                              <span className="h-1.5 w-1.5 rounded-full bg-white animate-pulse" />
                              LIVE
                            </span>
                          ) : null}
                          {(formatCreatorPublished(video.published) || video.published) && (
                            <span className="absolute bottom-2 left-2 rounded-md bg-black/70 px-1.5 py-0.5 text-[9.5px] font-semibold text-white/90 backdrop-blur-md">
                              {formatCreatorPublished(video.published) || video.published}
                            </span>
                          )}
                        </div>
                        <p className="mt-2.5 px-0.5 line-clamp-2 text-[13px] font-bold leading-snug text-white">
                          {video.title}
                        </p>
                      </button>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </div>
        )}
    </>
  );
};

export const CreatorVideoOverlay = React.memo(CreatorVideoOverlayInner);
CreatorVideoOverlay.displayName = 'CreatorVideoOverlay';
