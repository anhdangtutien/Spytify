import React from 'react';
import { Image as ImageIcon, ListMusic, Paperclip, Share2 } from 'lucide-react';
import { communityLabel } from '../labels';

interface CommunityPlusMenuProps {
  open: boolean;
  onClose: () => void;
  language: string;
  variant: 'server' | 'dm';
  isLight?: boolean;
  onUploadFile: () => void;
  onUploadImage: () => void;
  onShareAlbum: () => void;
  onAttachCurrentTrack?: () => void;
  attachCurrentTrackActive?: boolean;
  attachCurrentTrackLabel?: string;
}

/**
 * Discord-style "+" attachment menu shared by the server and DM composers.
 */
export const CommunityPlusMenu: React.FC<CommunityPlusMenuProps> = ({
  open,
  onClose,
  language,
  variant,
  isLight = false,
  onUploadFile,
  onUploadImage,
  onShareAlbum,
  onAttachCurrentTrack,
  attachCurrentTrackActive = false,
  attachCurrentTrackLabel,
}) => {
  if (!open) return null;
  const itemClass = `w-full flex items-center gap-2.5 px-2.5 py-2 rounded-lg text-left text-[12px] font-medium cursor-pointer transition-colors ${
    isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/[0.07] text-zinc-200'
  }`;
  return (
    <>
      <div className="fixed inset-0 z-40" onClick={onClose} />
      <div
        className={`absolute bottom-full left-0 mb-2 z-50 w-56 rounded-xl border p-1.5 shadow-2xl space-y-0.5 ${
          isLight
            ? 'bg-white border-slate-200 text-slate-800'
            : 'bg-[#141414] border-white/[0.08] text-zinc-200'
        }`}
      >
        <button type="button" onClick={onUploadFile} className={itemClass}>
          <Paperclip className="w-4 h-4 text-zinc-400 shrink-0" /> {communityLabel(language, 'attachFile')}
        </button>
        <button type="button" onClick={onUploadImage} className={itemClass}>
          <ImageIcon className="w-4 h-4 text-zinc-400 shrink-0" />{' '}
          {communityLabel(language, variant === 'server' ? 'attachImage' : 'sendImage')}
        </button>
        <button type="button" onClick={onShareAlbum} className={itemClass}>
          <ListMusic className="w-4 h-4 text-zinc-400 shrink-0" /> {communityLabel(language, 'shareAlbum')}
        </button>
        {onAttachCurrentTrack && attachCurrentTrackLabel && (
          <button
            type="button"
            onClick={onAttachCurrentTrack}
            className={`w-full flex items-center gap-2.5 px-2.5 py-2 rounded-lg text-left text-[12px] font-medium cursor-pointer transition-colors ${
              attachCurrentTrackActive
                ? isLight
                  ? 'bg-slate-100 text-slate-900 font-semibold'
                  : 'bg-white/[0.1] text-white font-semibold'
                : isLight
                  ? 'hover:bg-slate-100 text-slate-800'
                  : 'hover:bg-white/[0.07] text-zinc-200'
            }`}
          >
            <Share2 className="w-4 h-4 text-zinc-400 shrink-0" />
            <span className="truncate">{attachCurrentTrackLabel}</span>
          </button>
        )}
      </div>
    </>
  );
};
