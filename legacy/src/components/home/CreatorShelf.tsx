import React from 'react';
import { Plus, Play, X } from 'lucide-react';
import { YoutubeIcon, SpyJamIcon } from '../Icons';
import { LanguageCode, getTranslation, pickLang } from '../../locales/i18n';
import { optimizeCreatorAvatar } from './homeData';
import type { CreatorSuggestion, CreatorVideo, CreatorLiveVideo } from './homeData';
import { getContrastTextColor } from '../../utils/trackUtils';
import type { User } from '../../types';

interface CreatorShelfProps {
  currentUser?: User | null;
  accentColor: string;
  language: LanguageCode;
  creatorAvatars: Record<string, string>;
  creatorSuggestionList: CreatorSuggestion[];
  scrollRef: React.RefObject<HTMLDivElement | null>;
  renderHoverArrows: () => React.ReactNode;
  isAddingCreator: boolean;
  setIsAddingCreator: React.Dispatch<React.SetStateAction<boolean>>;
  newCreatorInput: string;
  setNewCreatorInput: (v: string) => void;
  newCreatorError: string;
  setNewCreatorError: (v: string) => void;
  setActiveCreator: React.Dispatch<React.SetStateAction<CreatorSuggestion | null>>;
  handleAddCustomCreator: (e: React.FormEvent) => void;
  handleRemoveCustomCreator: (arg: any) => void;
  recordCreatorView: (arg: any) => void;
  creatorVideos: CreatorVideo[];
  creatorLive: CreatorLiveVideo | null;
}

const CreatorShelfInner: React.FC<CreatorShelfProps> = ({
  currentUser,
  accentColor,
  language,
  creatorAvatars,
  creatorSuggestionList,
  scrollRef,
  renderHoverArrows,
  isAddingCreator,
  setIsAddingCreator,
  newCreatorInput,
  setNewCreatorInput,
  newCreatorError,
  setNewCreatorError,
  setActiveCreator,
  handleAddCustomCreator,
  handleRemoveCustomCreator,
  recordCreatorView,
  creatorVideos,
  creatorLive,
}) => {
  return (
    <>
      <div className="space-y-4">
        <div className="flex items-center justify-between gap-3 pb-1">
          <div className="flex items-center gap-3 min-w-0">
            <div
              className="relative h-11 w-11 shrink-0 overflow-hidden rounded-xl bg-[#202020] ring-1 ring-white/15 shadow-md"
            >
              {currentUser?.avatar ? (
                <img loading="lazy" decoding="async"
                  src={currentUser.avatar}
                  alt={currentUser.display_name || currentUser.username}
                  referrerPolicy="no-referrer"
                  className="h-full w-full object-cover"
                />
              ) : (
                <span
                  className="flex h-full w-full items-center justify-center text-base font-black text-white"
                  style={{ background: `linear-gradient(135deg, ${accentColor}, #202020)` }}
                >
                  {(currentUser?.display_name || currentUser?.username || 'S').slice(0, 1).toUpperCase()}
                </span>
              )}
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <p className="text-[11px] font-medium leading-tight text-zinc-400">
                  {pickLang(language, {
                    vi: 'Phổ biến với người xem',
                    en: 'Popular with viewers of',
                    ja: '視聴者に人気',
                    zh: '观众热门',
                    ko: '시청자 인기',
                  })}
                </p>
                <span className="inline-flex items-center gap-1 rounded-full bg-[#ff0033]/15 border border-[#ff0033]/30 px-2 py-0.5 text-[9.5px] font-bold uppercase tracking-wider text-[#ff5c7a]">
                  <YoutubeIcon className="h-2.5 w-2.5" />
                  Live &amp; Videos
                </span>
              </div>
              <h2 className="truncate text-lg font-extrabold tracking-tight leading-tight text-white sm:text-xl mt-0.5">
                {(currentUser?.display_name || currentUser?.username || '').trim() ||
                  pickLang(language, {
                    vi: 'YouTuber & Streamer',
                    en: 'YouTubers & Streamers',
                    ja: 'YouTuber・ストリーマー',
                    zh: 'YouTuber 与主播',
                    ko: '유튜버 & 스트리머',
                  })}
              </h2>
            </div>
          </div>
          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              onClick={() => {
                setIsAddingCreator(prev => !prev);
                setNewCreatorError('');
              }}
              className="inline-flex h-8 items-center gap-1 rounded-full border border-white/[0.12] bg-white/[0.05] px-3 text-[11px] font-semibold text-zinc-200 transition-colors hover:bg-white/[0.12] hover:text-white cursor-pointer"
            >
              <Plus className="h-3.5 w-3.5" />
              {pickLang(language, {
                vi: 'Thêm kênh',
                en: 'Add channel',
                ja: 'チャンネル追加',
                zh: '添加频道',
                ko: '채널 추가',
              })}
            </button>
          </div>
        </div>
        {isAddingCreator && (
          <form onSubmit={handleAddCustomCreator} className="flex flex-wrap items-center gap-2 rounded-2xl border border-white/[0.1] bg-white/[0.03] p-2.5">
            <input
              type="text"
              value={newCreatorInput}
              onChange={e => {
                setNewCreatorInput(e.target.value);
                if (newCreatorError) setNewCreatorError('');
              }}
              placeholder={pickLang(language, {
                vi: 'Nhập @handle hoặc link kênh YouTube (vd: @PewDiePie, youtube.com/@...)',
                en: 'Enter @handle or YouTube channel URL (e.g. @PewDiePie)',
                ja: '@handle またはチャンネルURLを入力',
                zh: '输入 @handle 或 YouTube 频道链接',
                ko: '@handle 또는 YouTube 채널 URL 입력',
              })}
              className="min-w-[220px] flex-1 rounded-full border border-white/[0.1] bg-black/40 px-3.5 py-1.5 text-xs text-white outline-none placeholder:text-zinc-500 focus:border-white/30"
              autoFocus
            />
            <button
              type="submit"
              className="rounded-full px-3.5 py-1.5 text-xs font-bold cursor-pointer transition-opacity hover:opacity-90"
              style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
            >
              {pickLang(language, { vi: 'Thêm', en: 'Add', ja: '追加', zh: '添加', ko: '추가' })}
            </button>
            <button
              type="button"
              onClick={() => {
                setIsAddingCreator(false);
                setNewCreatorError('');
              }}
              className="rounded-full border border-white/[0.1] px-2.5 py-1.5 text-xs text-zinc-400 hover:text-white cursor-pointer"
            >
              <X className="h-3.5 w-3.5" />
            </button>
            {newCreatorError && <p className="w-full px-1 text-[11px] text-rose-400">{newCreatorError}</p>}
          </form>
        )}
        <div className="relative group/shelf">
          {renderHoverArrows()}
          <div
            ref={scrollRef}
            className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
          >
          {creatorSuggestionList.map(creator => {
            const avatar = creatorAvatars[creator.handle];
            return (
              <button
                key={creator.handle}
                type="button"
                onClick={() => {
                  recordCreatorView(creator.handle);
                  setActiveCreator(creator);
                }}
                className="group relative w-[166px] sm:w-[180px] md:w-[192px] shrink-0 rounded-2xl bg-transparent p-2.5 transition-all duration-200 hover:-translate-y-0.5 hover:bg-white/[0.06] flex flex-col text-left cursor-pointer"
              >
                <div className="relative aspect-square w-full overflow-hidden rounded-xl bg-[#16161d] ring-1 ring-white/[0.08] shadow-md" data-keep-dark="true">
                  {creator.custom && (
                    <span
                      role="button"
                      tabIndex={0}
                      onClick={e => {
                        e.stopPropagation();
                        handleRemoveCustomCreator(creator.handle);
                      }}
                      onKeyDown={e => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.stopPropagation();
                          e.preventDefault();
                          handleRemoveCustomCreator(creator.handle);
                        }
                      }}
                      title={pickLang(language, { vi: 'Gỡ kênh', en: 'Remove channel', ja: '削除', zh: '移除频道', ko: '채널 제거' })}
                      className="absolute top-1.5 right-1.5 z-[4] flex h-6 w-6 items-center justify-center rounded-full bg-black/75 border border-white/15 text-zinc-300 opacity-0 transition-opacity hover:bg-black hover:text-white group-hover:opacity-100 cursor-pointer"
                    >
                      <X className="h-3 w-3" />
                    </span>
                  )}
                  <span
                    className="absolute inset-0 flex items-center justify-center text-3xl font-black text-white"
                    style={{ background: `linear-gradient(135deg, ${creator.color}, #16161d)` }}
                  >
                    {creator.name.slice(0, 1).toUpperCase()}
                  </span>
                  {avatar && (
                    <img
                      src={optimizeCreatorAvatar(avatar)}
                      alt={creator.name}
                      referrerPolicy="no-referrer"
                      loading="lazy"
                      decoding="async"
                      className="relative z-[1] h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                      onError={e => {
                        e.currentTarget.style.display = 'none';
                      }}
                    />
                  )}
                  <div className="pointer-events-none absolute inset-x-0 bottom-0 z-[2] h-14 bg-gradient-to-t from-black/75 via-black/20 to-transparent opacity-65 transition-opacity group-hover:opacity-95" />
                  <span className="absolute bottom-2 right-2 z-[3] flex h-10 w-10 translate-y-2 items-center justify-center rounded-full bg-[#ff0033] text-white opacity-0 shadow-xl shadow-[#ff0033]/35 transition-all duration-200 group-hover:translate-y-0 group-hover:opacity-100">
                    <Play className="h-4 w-4 fill-current ml-0.5" />
                  </span>
                </div>
                <p className="mt-2.5 px-0.5 truncate text-[13px] font-bold tracking-tight text-white">{creator.name}</p>
                <p className="px-0.5 mt-1 flex items-center gap-1.5 truncate text-[11px] text-zinc-400">
                  <span className="h-1.5 w-1.5 rounded-full shrink-0" style={{ backgroundColor: creator.color }} />
                  <span className="truncate">{creator.tag}</span>
                </p>
              </button>
            );
          })}
          </div>
        </div>
      </div>

    </>
  );
};

export const CreatorShelf = React.memo(CreatorShelfInner);
CreatorShelf.displayName = 'CreatorShelf';
