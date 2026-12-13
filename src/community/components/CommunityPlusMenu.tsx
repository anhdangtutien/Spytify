import React from 'react';
import { Image as ImageIcon, ListMusic, Paperclip } from 'lucide-react';
import { communityLabel } from '../labels';

interface CommunityPlusMenuProps {
  open: boolean;
  onClose: () => void;
  language: string;
  variant: 'server' | 'dm';
  onUploadFile: () => void;
  onUploadImage: () => void;
  onShareAlbum: () => void;
}

/**
 * Discord-style "+" attachment menu shared by the server and DM composers.
 * The server variant also shows the "coming soon" placeholders.
 */
export const CommunityPlusMenu: React.FC<CommunityPlusMenuProps> = ({
  open,
  onClose,
  language,
  variant,
  onUploadFile,
  onUploadImage,
  onShareAlbum,
}) => {
  if (!open) return null;
  const itemClass =
    'w-full flex items-center gap-2.5 px-3 py-2 text-left text-[12px] font-medium text-zinc-200 hover:bg-white/10 cursor-pointer';
  return (
    <>
      <div className="fixed inset-0 z-40" onClick={onClose} />
      <div
        className={`absolute bottom-full left-0 mb-2 z-50 ${variant === 'server' ? 'w-60' : 'w-56'} rounded-xl border border-white/10 bg-[#1b1b1e] py-1.5 shadow-2xl`}
      >
        <button type="button" onClick={onUploadFile} className={itemClass}>
          <Paperclip className="w-4 h-4 text-zinc-400" /> {communityLabel(language, 'attachFile')}
        </button>
        <button type="button" onClick={onUploadImage} className={itemClass}>
          <ImageIcon className="w-4 h-4 text-zinc-400" />{' '}
          {communityLabel(language, variant === 'server' ? 'attachImage' : 'sendImage')}
        </button>
        <button type="button" onClick={onShareAlbum} className={itemClass}>
          <ListMusic className="w-4 h-4 text-zinc-400" /> {communityLabel(language, 'shareAlbum')}
        </button>
        {variant === 'server' && (
          <>
            <div className="my-1 h-px bg-white/10" />
            <div className="px-3 py-1.5 text-[11px] text-zinc-500">{communityLabel(language, 'comingSoonPoll')}</div>
            <div className="px-3 py-1.5 text-[11px] text-zinc-500">{communityLabel(language, 'comingSoonSchedule')}</div>
            <div className="px-3 py-1.5 text-[11px] text-zinc-500">{communityLabel(language, 'comingSoonVoiceNote')}</div>
          </>
        )}
      </div>
    </>
  );
};
