import React, { useState, useMemo } from 'react';
import { X, FolderPlus, Check, Search, Music, Sparkles, Clock3, Disc } from 'lucide-react';
import { Track } from '../types';
import { LanguageCode, getTranslation } from '../locales/i18n';
import { getContrastTextColor, optimizeThumbnailUrl, handleImageError, sanitizeTrackTitle } from '../utils/trackUtils';

interface CreateAlbumFromSelectionModalProps {
  isOpen: boolean;
  onClose: () => void;
  availableTracks: Track[];
  onCreateAlbum: (title: string, description: string, selectedTracks: Track[]) => void;
  language?: LanguageCode;
  accentColor?: string;
  initialTitle?: string;
  initialSelectAll?: boolean;
}

export const CreateAlbumFromSelectionModal: React.FC<CreateAlbumFromSelectionModalProps> = ({
  isOpen,
  onClose,
  availableTracks,
  onCreateAlbum,
  language = 'vi',
  accentColor = '#ff2a55',
  initialTitle = '',
  initialSelectAll = false,
}) => {
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [selectedTrackIds, setSelectedTrackIds] = useState<Set<string>>(() => new Set());
  const [searchQuery, setSearchQuery] = useState('');

  // Reset state when opened
  React.useEffect(() => {
    if (isOpen) {
      setTitle((initialTitle || '').trim());
      setDescription('');
      setSelectedTrackIds(
        initialSelectAll ? new Set(availableTracks.map(t => t.id)) : new Set()
      );
      setSearchQuery('');
    }
  }, [isOpen, availableTracks, initialTitle, initialSelectAll]);

  const filteredTracks = useMemo(() => {
    if (!searchQuery.trim()) return availableTracks;
    const q = searchQuery.toLowerCase().trim();
    return availableTracks.filter(t => 
      t.title.toLowerCase().includes(q) || 
      t.artist.toLowerCase().includes(q)
    );
  }, [availableTracks, searchQuery]);

  if (!isOpen) return null;

  const handleToggleTrack = (trackId: string) => {
    setSelectedTrackIds(prev => {
      const next = new Set(prev);
      if (next.has(trackId)) {
        next.delete(trackId);
      } else {
        next.add(trackId);
      }
      return next;
    });
  };

  const handleSelectAll = () => {
    setSelectedTrackIds(new Set(filteredTracks.map(t => t.id)));
  };

  const handleDeselectAll = () => {
    setSelectedTrackIds(new Set());
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim() || selectedTrackIds.size === 0) return;

    const chosenTracks = availableTracks.filter(t => selectedTrackIds.has(t.id));
    onCreateAlbum(title.trim(), description.trim(), chosenTracks);
    onClose();
  };

  const formatDuration = (secs: number) => {
    if (!secs || secs <= 0) return '';
    const m = Math.floor(secs / 60);
    const s = Math.floor(secs % 60);
    return `${m}:${s < 10 ? '0' : ''}${s}`;
  };

  return (
    <div
      className="fixed inset-0 bg-black/80 backdrop-blur-md z-[9999] flex items-center justify-center p-3 sm:p-5 select-none animate-in fade-in duration-150"
      onMouseDown={e => {
        if (e.target === e.currentTarget) onClose();
      }}
      onClick={e => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="w-full max-w-xl bg-[#0e0e0e] border border-white/[0.08] rounded-2xl shadow-[0_24px_64px_rgba(0,0,0,0.85)] flex flex-col max-h-[90vh] overflow-hidden text-white"
        onMouseDown={e => e.stopPropagation()}
        onClick={e => e.stopPropagation()}
      >
        {/* Header */}
        <div className="flex items-center justify-between px-5 py-4 border-b border-white/[0.07] shrink-0">
          <div className="flex items-center gap-3 min-w-0">
            <div
              className="w-9 h-9 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0"
            >
              <FolderPlus className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <h3 className="text-[15px] font-semibold text-white tracking-tight flex items-center gap-2">
                <span className="truncate">{language === 'vi' ? 'Tạo Album từ nhạc tải xuống' : 'Create Custom Album'}</span>
                <span
                  className="text-[10px] font-medium px-2 py-0.5 rounded-md bg-white/[0.07] text-zinc-300 border border-white/[0.08] shrink-0"
                >
                  {language === 'vi' ? 'Chọn bài' : 'Curate'}
                </span>
              </h3>
              <p className="text-xs text-zinc-400 mt-0.5 truncate">
                {language === 'vi'
                  ? 'Đặt tên album riêng (EDM, Chill, Rap...) và tích chọn các bài hát tương ứng'
                  : 'Name your album by genre and choose specific songs to include'}
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer shrink-0"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Form & Selection Body */}
        <form onSubmit={handleSubmit} className="flex-1 flex flex-col min-h-0">
          <div className="p-5 space-y-4 overflow-y-auto overscroll-contain flex-1 no-scrollbar">
            {/* Title & Description Inputs */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {language === 'vi' ? 'Tên Album (Thể loại / Playlist)' : 'Album Name'} <span className="text-red-400">*</span>
                </label>
                <input
                  type="text"
                  required
                  autoFocus
                  value={title}
                  onChange={e => setTitle(e.target.value)}
                  placeholder={language === 'vi' ? 'VD: Nhạc EDM, Lo-Fi Chill, Rap Việt...' : 'e.g. EDM Party, Lo-Fi Chill...'}
                  className="w-full px-3.5 py-2.5 bg-[#09090c] border border-white/[0.08] rounded-xl text-xs text-white placeholder:text-zinc-500 outline-none focus:border-white/30 transition-colors"
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {language === 'vi' ? 'Mô tả ngắn (tùy chọn)' : 'Description (Optional)'}
                </label>
                <input
                  type="text"
                  value={description}
                  onChange={e => setDescription(e.target.value)}
                  placeholder={language === 'vi' ? 'VD: Tuyển tập những bài hát năng lượng cao...' : 'Brief mood or notes...'}
                  className="w-full px-3.5 py-2.5 bg-[#09090c] border border-white/[0.08] rounded-xl text-xs text-white placeholder:text-zinc-500 outline-none focus:border-white/30 transition-colors"
                />
              </div>
            </div>

            {/* Song Selection Toolbar */}
            <div className="pt-1">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 pb-2.5">
                <div className="flex items-center gap-2">
                  <span className="text-xs font-semibold text-white flex items-center gap-1.5">
                    <Music className="w-3.5 h-3.5 text-zinc-400" />
                    <span>{language === 'vi' ? 'Chọn bài hát đưa vào Album' : 'Select Tracks to Add'}</span>
                  </span>
                  <span
                    className="text-[11px] font-medium px-2 py-0.5 rounded-md bg-white/[0.07] text-zinc-300 tabular-nums"
                  >
                    {selectedTrackIds.size}/{availableTracks.length}
                  </span>
                </div>

                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={handleSelectAll}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-300 hover:text-white transition-colors cursor-pointer"
                  >
                    {language === 'vi' ? 'Chọn tất cả' : 'Select All'}
                  </button>
                  <button
                    type="button"
                    onClick={handleDeselectAll}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-400 hover:text-white transition-colors cursor-pointer"
                  >
                    {language === 'vi' ? 'Bỏ chọn' : 'Deselect All'}
                  </button>
                </div>
              </div>

              {/* Search filter if there are several songs */}
              {availableTracks.length > 3 && (
                <div className="relative mb-2.5">
                  <Search className="w-3.5 h-3.5 text-zinc-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input
                    type="text"
                    value={searchQuery}
                    onChange={e => setSearchQuery(e.target.value)}
                    placeholder={language === 'vi' ? 'Lọc nhanh tên bài hát hoặc nghệ sĩ...' : 'Filter song or artist...'}
                    className="w-full pl-8.5 pr-3 py-2 bg-[#09090c] border border-white/[0.08] rounded-xl text-xs text-white placeholder:text-zinc-500 outline-none focus:border-white/30 transition-colors"
                  />
                </div>
              )}

              {/* Tracks Checkbox List */}
              <div className="border border-white/[0.07] rounded-xl bg-white/[0.02] divide-y divide-white/[0.05] max-h-64 overflow-y-auto overscroll-contain no-scrollbar">
                {filteredTracks.length === 0 ? (
                  <div className="p-6 text-center text-zinc-500 text-xs">
                    {language === 'vi' ? 'Không tìm thấy bài hát nào' : 'No tracks found'}
                  </div>
                ) : (
                  filteredTracks.map(track => {
                    const isSelected = selectedTrackIds.has(track.id);
                    return (
                      <div
                        key={track.id}
                        onClick={() => handleToggleTrack(track.id)}
                        className={`px-3 py-2 flex items-center justify-between gap-3 cursor-pointer transition-colors ${
                          isSelected ? 'bg-white/[0.06]' : 'hover:bg-white/[0.03]'
                        }`}
                      >
                        <div className="flex items-center gap-3 overflow-hidden flex-1">
                          {/* Checkbox */}
                          <div
                            className={`w-4 h-4 rounded border flex items-center justify-center shrink-0 transition-colors ${
                              isSelected
                                ? 'border-white bg-white text-[#09090b]'
                                : 'border-white/20 bg-white/[0.04]'
                            }`}
                          >
                            {isSelected && <Check className="w-3 h-3 stroke-[3]" />}
                          </div>

                          {/* Thumbnail */}
                          <div className="w-8 h-8 rounded-lg overflow-hidden bg-[#09090c] shrink-0 border border-white/[0.08] flex items-center justify-center">
                            {track.cover_art ? (
                              <img
                                src={optimizeThumbnailUrl(track.cover_art, track.path_or_url || track.id)}
                                alt={track.title}
                                referrerPolicy="no-referrer"
                                onError={(e) => handleImageError(e, track.path_or_url || track.id)}
                                className="w-full h-full object-cover"
                              />
                            ) : (
                              <Disc className="w-4 h-4 text-zinc-500" />
                            )}
                          </div>

                          {/* Title & Artist */}
                          <div className="overflow-hidden flex-1">
                            <p className={`text-xs font-semibold truncate ${isSelected ? 'text-white' : 'text-zinc-200'}`}>
                              {sanitizeTrackTitle(track.title)}
                            </p>
                            <p className="text-[11px] text-zinc-500 truncate">
                              {track.artist || 'Unknown Artist'}
                            </p>
                          </div>
                        </div>

                        {/* Duration */}
                        <div className="text-[11px] text-zinc-500 tabular-nums shrink-0">
                          {formatDuration(track.duration_secs)}
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          </div>

          {/* Footer Submit */}
          <div className="px-5 py-3.5 border-t border-white/[0.07] bg-[#0b0b0f] flex items-center justify-between shrink-0">
            <span className="text-xs text-zinc-400">
              {selectedTrackIds.size === 0
                ? (language === 'vi' ? 'Chọn ít nhất 1 bài hát' : 'Select at least 1 track')
                : (language === 'vi' ? `Đã chọn ${selectedTrackIds.size} bài hát` : `${selectedTrackIds.size} tracks selected`)}
            </span>

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 rounded-xl text-xs font-medium bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white transition-colors cursor-pointer"
              >
                {language === 'vi' ? 'Hủy' : 'Cancel'}
              </button>
              <button
                type="submit"
                disabled={!title.trim() || selectedTrackIds.size === 0}
                className="px-4 py-2 rounded-xl text-xs font-semibold bg-white hover:bg-zinc-200 text-[#09090b] transition-colors cursor-pointer disabled:opacity-40 flex items-center gap-1.5"
              >
                <FolderPlus className="w-3.5 h-3.5" />
                <span>
                  {language === 'vi'
                    ? `Tạo Album (${selectedTrackIds.size} bài)`
                    : `Create Album (${selectedTrackIds.size})`}
                </span>
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
};
