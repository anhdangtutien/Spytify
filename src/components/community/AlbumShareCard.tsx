import React, { useState } from 'react';
import { Disc, Play, BookmarkPlus, Check, Music2, X } from 'lucide-react';
import { SharedAlbumEmbed, Track, UserAlbum } from '../../types';
import { LanguageCode, pickLang } from '../../locales/i18n';
import { getContrastTextColor, optimizeThumbnailUrl, handleImageError } from '../../utils/trackUtils';

interface AlbumShareCardProps {
  album: SharedAlbumEmbed;
  onPlayAlbum: (album: SharedAlbumEmbed) => void;
  onSaveAlbum?: (album: SharedAlbumEmbed) => void;
  isLight: boolean;
  accentColor: string;
  language?: LanguageCode;
}

export const AlbumShareCard: React.FC<AlbumShareCardProps> = ({
  album,
  onPlayAlbum,
  onSaveAlbum,
  isLight,
  accentColor,
  language = 'vi',
}) => {
  const [saved, setSaved] = useState(false);
  const coverUrl = album.cover_image || album.tracks[0]?.cover_art || null;
  const previewTracks = (album.tracks || []).slice(0, 3);

  const handleSave = () => {
    if (!onSaveAlbum || saved) return;
    onSaveAlbum(album);
    setSaved(true);
  };

  return (
    <div
      className={`mt-2 w-full max-w-sm rounded-xl border overflow-hidden shadow-sm ${
        isLight
          ? 'bg-slate-50 border-slate-200 text-slate-900'
          : 'bg-[#11141b] border-white/[0.1] text-zinc-100'
      }`}
    >
      <div className="p-3 flex items-center gap-3">
        <div
          className={`w-14 h-14 rounded-lg overflow-hidden shrink-0 flex items-center justify-center border ${
            isLight ? 'bg-slate-200 border-slate-300' : 'bg-white/[0.06] border-white/10'
          }`}
        >
          {coverUrl ? (
            <img
              src={optimizeThumbnailUrl(coverUrl)}
              onError={handleImageError}
              alt={album.name}
              className="w-full h-full object-cover"
            />
          ) : (
            <Disc className="w-6 h-6 opacity-60" style={{ color: accentColor }} />
          )}
        </div>

        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-1.5 text-[10px] font-bold uppercase tracking-wider opacity-65">
            <span>
              {pickLang(language, {
                vi: 'Album chia sẻ',
                en: 'Shared Album',
                ja: '共有アルバム',
                zh: '分享专辑',
                ko: '공유된 앨범',
              })}
            </span>
            <span>·</span>
            <span>{album.tracks.length} tracks</span>
          </div>
          <p className="text-xs font-bold truncate mt-0.5">{album.name}</p>
          {album.creator_name && (
            <p className="text-[11px] opacity-65 truncate">by {album.creator_name}</p>
          )}
        </div>
      </div>

      {previewTracks.length > 0 && (
        <div
          className={`px-3 py-1.5 border-t space-y-1 text-[11px] ${
            isLight ? 'border-slate-200/80 bg-white/70' : 'border-white/[0.06] bg-black/20'
          }`}
        >
          {previewTracks.map((tr: Track, idx: number) => (
            <div key={`${tr.id}-${idx}`} className="flex items-center gap-1.5 truncate opacity-85">
              <Music2 className="w-3 h-3 shrink-0 opacity-60" />
              <span className="truncate font-medium">{tr.title}</span>
              <span className="opacity-55 truncate shrink-0">— {tr.artist}</span>
            </div>
          ))}
          {album.tracks.length > 3 && (
            <p className="text-[10px] opacity-55">+{album.tracks.length - 3} more</p>
          )}
        </div>
      )}

      <div
        className={`px-3 py-2 border-t flex items-center gap-2 ${
          isLight ? 'border-slate-200/80' : 'border-white/[0.06]'
        }`}
      >
        <button
          type="button"
          onClick={() => onPlayAlbum(album)}
          disabled={album.tracks.length === 0}
          className="flex-1 py-1.5 px-3 rounded-lg text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer transition-opacity hover:opacity-90 disabled:opacity-40"
          style={{
            backgroundColor: accentColor,
            color: getContrastTextColor(accentColor),
          }}
        >
          <Play className="w-3.5 h-3.5 fill-current" />
          <span>
            {pickLang(language, {
              vi: 'Phát ngay',
              en: 'Play Now',
              ja: '今すぐ再生',
              zh: '立即播放',
              ko: '지금 재생',
            })}
          </span>
        </button>

        {onSaveAlbum && (
          <button
            type="button"
            onClick={handleSave}
            disabled={saved}
            className={`py-1.5 px-3 rounded-lg text-xs font-semibold border flex items-center gap-1.5 cursor-pointer transition-colors disabled:opacity-80 ${
              isLight
                ? 'bg-white border-slate-300 text-slate-800 hover:bg-slate-100'
                : 'bg-white/[0.06] border-white/10 text-zinc-200 hover:bg-white/10'
            }`}
          >
            {saved ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <BookmarkPlus className="w-3.5 h-3.5" />}
            <span>
              {saved
                ? pickLang(language, {
                    vi: 'Đã lưu',
                    en: 'Saved',
                    ja: '保存済',
                    zh: '已保存',
                    ko: '저장됨',
                  })
                : pickLang(language, {
                    vi: 'Lưu Album',
                    en: 'Save',
                    ja: '保存',
                    zh: '收藏',
                    ko: '저장',
                  })}
            </span>
          </button>
        )}
      </div>
    </div>
  );
};

interface AlbumSharePickerPopoverProps {
  albums: UserAlbum[];
  onSelectAlbum: (album: UserAlbum) => void;
  onClose: () => void;
  isLight: boolean;
  accentColor: string;
  language?: LanguageCode;
}

export const AlbumSharePickerPopover: React.FC<AlbumSharePickerPopoverProps> = ({
  albums,
  onSelectAlbum,
  onClose,
  isLight,
  accentColor,
  language = 'vi',
}) => {
  return (
    <div
      className={`mb-2 p-2.5 rounded-xl border shadow-xl max-h-56 flex flex-col ${
        isLight
          ? 'bg-white border-slate-200 text-slate-900'
          : 'bg-[#12151d] border-white/15 text-zinc-100'
      }`}
    >
      <div className="flex items-center justify-between pb-1.5 mb-1.5 border-b border-current/10 shrink-0">
        <span className="text-xs font-bold">
          {pickLang(language, {
            vi: 'Chọn Album để chia sẻ',
            en: 'Select an Album to Share',
            ja: '共有するアルバムを選択',
            zh: '选择要分享的专辑',
            ko: '공유할 앨범 선택',
          })}
        </span>
        <button
          type="button"
          onClick={onClose}
          className="p-1 rounded-md hover:bg-current/10 cursor-pointer"
        >
          <X className="w-3.5 h-3.5" />
        </button>
      </div>

      {albums.length === 0 ? (
        <p className="text-xs opacity-65 py-4 text-center">
          {pickLang(language, {
            vi: 'Bạn chưa có album nào trong thư viện.',
            en: 'You have no albums in your library yet.',
            ja: 'ライブラリにアルバムがまだありません。',
            zh: '曲库中还没有专辑。',
            ko: '라이브러리에 아직 앨범이 없습니다.',
          })}
        </p>
      ) : (
        <div className="overflow-y-auto space-y-1 no-scrollbar">
          {albums.map(alb => (
            <button
              key={alb.id}
              type="button"
              onClick={() => onSelectAlbum(alb)}
              className={`w-full px-2.5 py-2 rounded-lg flex items-center justify-between gap-2 text-left text-xs transition-colors cursor-pointer ${
                isLight ? 'hover:bg-slate-100' : 'hover:bg-white/[0.07]'
              }`}
            >
              <div className="min-w-0 flex items-center gap-2">
                <Disc className="w-4 h-4 shrink-0" style={{ color: accentColor }} />
                <span className="font-semibold truncate">{alb.title}</span>
              </div>
              <span className="text-[11px] opacity-65 shrink-0 tabular-nums">
                {alb.tracks.length}
              </span>
            </button>
          ))}
        </div>
      )}
    </div>
  );
};
