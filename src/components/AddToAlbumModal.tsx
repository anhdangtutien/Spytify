import React, { useState } from 'react';
import { X, Plus, FolderPlus, Check, Disc, Music } from 'lucide-react';
import { Track, UserAlbum } from '../types';
import { LanguageCode, getTranslation } from '../locales/i18n';
import { getContrastTextColor, sanitizeTrackTitle } from '../utils/trackUtils';

interface AddToAlbumModalProps {
  isOpen: boolean;
  onClose: () => void;
  trackToAdd: Track | null;
  albums: UserAlbum[];
  onAddTrackToAlbum: (albumId: string, track: Track) => void;
  onCreateAlbum: (title: string, description: string, initialTracks?: Track[]) => UserAlbum;
  language?: LanguageCode;
  accentColor?: string;
}

const normalizeStr = (s: string) => (s || '').trim().toLowerCase().replace(/\s+/g, ' ');

export const AddToAlbumModal: React.FC<AddToAlbumModalProps> = ({
  isOpen,
  onClose,
  trackToAdd,
  albums,
  onAddTrackToAlbum,
  onCreateAlbum,
  language = 'vi',
  accentColor = '#00E5FF',
}) => {
  const [isCreatingNew, setIsCreatingNew] = useState(false);
  const [newAlbumTitle, setNewAlbumTitle] = useState('');
  const [addedAlbumId, setAddedAlbumId] = useState<string | null>(null);

  if (!isOpen || !trackToAdd) return null;

  const isTrackInAlbum = (album: UserAlbum, track: Track) => {
    return (album.tracks || []).some(t => 
      t.id === track.id || 
      normalizeStr(t.title) === normalizeStr(track.title)
    );
  };

  const handleSelectAlbum = (albumId: string) => {
    const targetAlbum = albums.find(a => a.id === albumId);
    if (targetAlbum && isTrackInAlbum(targetAlbum, trackToAdd)) {
      setAddedAlbumId(albumId);
      setTimeout(() => {
        setAddedAlbumId(null);
        onClose();
      }, 500);
      return;
    }

    onAddTrackToAlbum(albumId, trackToAdd);
    setAddedAlbumId(albumId);
    setTimeout(() => {
      setAddedAlbumId(null);
      onClose();
    }, 600);
  };

  const handleCreateAndAdd = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newAlbumTitle.trim()) return;
    onCreateAlbum(newAlbumTitle.trim(), '', trackToAdd ? [trackToAdd] : []);
    setNewAlbumTitle('');
    setIsCreatingNew(false);
    onClose();
  };

  return (
    <div className="fixed inset-0 bg-black/80 backdrop-blur-md z-[9999] flex items-center justify-center p-4 select-none animate-in fade-in duration-150">
      <div className="w-full max-w-sm bg-[#0e0e12] border border-white/[0.08] rounded-2xl p-5 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white">
        <button
          onClick={onClose}
          className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
        >
          <X className="w-4 h-4" />
        </button>

        <div className="flex items-center gap-3 mb-4 pr-8">
          <div
            className="w-9 h-9 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0"
          >
            <FolderPlus className="w-4 h-4" />
          </div>
          <div className="min-w-0">
            <h3 className="text-[15px] font-semibold text-white tracking-tight">{getTranslation(language, 'player.addToAlbum')}</h3>
            <p className="text-xs text-zinc-400 truncate mt-0.5" title={trackToAdd.title}>
              {sanitizeTrackTitle(trackToAdd.title)}
            </p>
          </div>
        </div>

        {isCreatingNew ? (
          <form onSubmit={handleCreateAndAdd} className="space-y-3 pt-1">
            <input
              type="text"
              required
              value={newAlbumTitle}
              onChange={(e) => setNewAlbumTitle(e.target.value)}
              placeholder={getTranslation(language, 'album.namePlaceholder') || "Album name..."}
              className="w-full px-3.5 py-2.5 bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 rounded-xl text-xs outline-none focus:border-white/30 transition-colors"
              autoFocus
            />
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setIsCreatingNew(false)}
                className="px-3.5 py-2 rounded-xl bg-white/[0.06] hover:bg-white/[0.11] text-xs font-medium text-zinc-300 hover:text-white transition-colors cursor-pointer"
              >
                {getTranslation(language, 'popup.close')}
              </button>
              <button
                type="submit"
                disabled={!newAlbumTitle.trim()}
                className="px-4 py-2 rounded-xl bg-white hover:bg-zinc-200 text-[#09090b] text-xs font-semibold transition-colors cursor-pointer disabled:opacity-40"
              >
                {getTranslation(language, 'album.createAndAdd') || getTranslation(language, 'album.createTitle') || 'Create Album'}
              </button>
            </div>
          </form>
        ) : (
          <div className="space-y-3 pt-1">
            <button
              onClick={() => setIsCreatingNew(true)}
              className="w-full p-2.5 rounded-xl border border-dashed border-white/[0.16] hover:border-white/35 bg-white/[0.025] hover:bg-white/[0.05] text-xs font-semibold text-white flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              <Plus className="w-4 h-4 text-zinc-300" />
              <span>{getTranslation(language, 'album.createTitle') || 'Create Album'}</span>
            </button>

            <div className="max-h-60 overflow-y-auto space-y-1.5 pr-1 no-scrollbar">
              {albums.length === 0 ? (
                <p className="text-xs text-zinc-500 text-center py-5">{getTranslation(language, 'album.noAlbums') || "No albums yet"}</p>
              ) : (
                albums.map((a) => {
                  const alreadyIn = isTrackInAlbum(a, trackToAdd);
                  const isJustAdded = addedAlbumId === a.id;

                  return (
                    <button
                      key={a.id}
                      onClick={() => handleSelectAlbum(a.id)}
                      className="w-full p-2.5 rounded-xl bg-white/[0.025] hover:bg-white/[0.06] border border-white/[0.07] flex items-center justify-between text-left transition-colors cursor-pointer group"
                    >
                      <div className="flex items-center gap-2.5 overflow-hidden">
                        <div
                          className="w-8 h-8 rounded-lg bg-[#09090c] border border-white/[0.08] flex items-center justify-center flex-shrink-0 text-zinc-300"
                        >
                          <Disc className="w-4 h-4" />
                        </div>
                        <div className="overflow-hidden">
                          <p className="text-xs font-semibold text-white truncate">{a.title}</p>
                          <p className="text-[11px] text-zinc-500">{getTranslation(language, 'album.trackCount', { count: a.tracks.length })}</p>
                        </div>
                      </div>

                      {isJustAdded || alreadyIn ? (
                        <span className="text-[11px] flex items-center gap-1 font-medium text-emerald-400 shrink-0">
                          <Check className="w-3.5 h-3.5" />
                          <span>{isJustAdded ? getTranslation(language, 'toast.addedToAlbum') : getTranslation(language, 'toast.albumTrackExists')}</span>
                        </span>
                      ) : (
                        <span className="opacity-0 group-hover:opacity-100 text-[11px] text-zinc-300 font-medium transition-opacity shrink-0">
                          + Thêm
                        </span>
                      )}
                    </button>
                  );
                })
              )}
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
