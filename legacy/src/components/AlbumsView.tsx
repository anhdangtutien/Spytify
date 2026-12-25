import React, { useState, useMemo, useRef, useEffect } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { 
  Plus, Disc, Play, Pause, Shuffle, Search, Trash2, Music, ArrowLeft, Clock3, FolderPlus, 
  Layers, Check, CheckCircle2, AlertTriangle, X, Pencil, Image as ImageIcon, GripVertical,
  Download, ArrowDownCircle, Loader2, Square, ListStart, ListPlus, Link2
} from 'lucide-react';
import { SearchResult, Track, User, UserAlbum } from '../types';
import { deduplicateTracks, getContrastTextColor, optimizeThumbnailUrl, handleImageError } from '../utils/trackUtils';
import {
  ImportedPlaylistMetadata,
  detectExternalPlaylistProvider,
  pickBestYoutubeMatchForImportedTrackNative,
} from '../utils/playlistImportMatch';
import { LanguageCode, getTranslation } from '../locales/i18n';
import { YoutubeIcon, SpotifyIcon, SoundCloudIcon, AudiusIcon } from './Icons';
import { SourceBadge } from './SourceBadge';
import { isTrackLiveBroadcast } from '../utils/liveTrack';

interface AlbumsViewProps {
  albums: UserAlbum[];
  onCreateAlbum: (title: string, description: string) => void;
  onImportAlbum?: (
    title: string,
    description: string,
    tracks: Track[],
    coverArt?: string | null
  ) => UserAlbum;
  onDeleteAlbum: (albumId: string) => void;
  onUpdateAlbum?: (albumId: string, updates: Partial<UserAlbum>) => void;
  onRemoveTrackFromAlbum: (albumId: string, trackId: string) => void;
  onPlayTrack: (track: Track, albumTracks?: Track[]) => void;
  onPlayAlbum: (album: UserAlbum) => void;
  currentTrack: Track | null;
  isPlaying: boolean;
  favorites: Set<string>;
  onToggleFavorite: (trackId: string) => void;
  onTogglePlay: () => void;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  seasonalTheme?: 'none' | 'christmas';
  language?: LanguageCode;
  availableTracks?: Track[];
  onDownloadAlbum?: (album: UserAlbum) => void;
  onCancelDownloadAlbum?: (albumId: string) => void;
  downloadingAlbumId?: string | null;
  onDownloadTrack?: (track: Track) => void;
  downloadingTrackIds?: Set<string>;
  currentUser?: User | null;
  onPlayNext?: (track: Track) => void;
  onAddToQueue?: (track: Track) => void;
  selectedAlbumId?: string | null;
  onSelectAlbumId?: (albumId: string | null) => void;
}

export const AlbumsView: React.FC<AlbumsViewProps> = ({
  albums,
  onCreateAlbum,
  onImportAlbum,
  onDeleteAlbum,
  onUpdateAlbum,
  onRemoveTrackFromAlbum,
  onPlayTrack,
  onPlayAlbum,
  currentTrack,
  isPlaying,
  favorites,
  onToggleFavorite,
  onTogglePlay,
  accentColor = '#ff2a55',
  themeMode = 'dark',
  seasonalTheme = 'none',
  language = 'vi',
  availableTracks = [],
  onDownloadAlbum,
  onCancelDownloadAlbum,
  downloadingAlbumId,
  onDownloadTrack,
  downloadingTrackIds,
  currentUser,
  onPlayNext,
  onAddToQueue,
  selectedAlbumId: controlledSelectedAlbumId,
  onSelectAlbumId,
}) => {
  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';
  const isChristmasLight = isLight && isChristmas;
  const isChristmasDark = !isLight && isChristmas;
  const [internalSelectedAlbumId, setInternalSelectedAlbumId] = useState<string | null>(null);
  const selectedAlbumId =
    controlledSelectedAlbumId !== undefined ? controlledSelectedAlbumId : internalSelectedAlbumId;
  const setSelectedAlbumId = (nextId: string | null) => {
    if (onSelectAlbumId) {
      onSelectAlbumId(nextId);
    }
    if (controlledSelectedAlbumId === undefined) {
      setInternalSelectedAlbumId(nextId);
    }
  };
  const [albumFilterQuery, setAlbumFilterQuery] = useState('');
  const [isDetailCoverHovered, setIsDetailCoverHovered] = useState(false);

  useEffect(() => {
    setAlbumFilterQuery('');
    setIsDetailCoverHovered(false);
  }, [selectedAlbumId]);
  const [isCreateModalOpen, setIsCreateModalOpen] = useState(false);
  const [newTitle, setNewTitle] = useState('');
  const [newDesc, setNewDesc] = useState('');

  // Add Tracks to Current Album State
  const [isAddTracksModalOpen, setIsAddTracksModalOpen] = useState(false);
  const [selectedTracksToAdd, setSelectedTracksToAdd] = useState<Set<string>>(() => new Set());
  const [trackSearchQuery, setTrackSearchQuery] = useState('');

  // Edit Modal State
  const [isEditModalOpen, setIsEditModalOpen] = useState(false);
  const [editTitle, setEditTitle] = useState('');
  const [editDesc, setEditDesc] = useState('');
  const [editCoverArt, setEditCoverArt] = useState('');

  // Delete Album Confirmation Pop-up State
  const [albumToDelete, setAlbumToDelete] = useState<UserAlbum | null>(null);

  // Import Album from YouTube / Spotify Link Modal State
  const [isImportModalOpen, setIsImportModalOpen] = useState(false);
  const [importUrl, setImportUrl] = useState('');
  const [importCustomTitle, setImportCustomTitle] = useState('');
  const [isImporting, setIsImporting] = useState(false);
  const [importPhase, setImportPhase] = useState<'idle' | 'fetching' | 'matching'>('idle');
  const [importPreviewMeta, setImportPreviewMeta] = useState<{
    title: string;
    coverArt?: string | null;
    total: number;
    processed: number;
    matched: number;
  } | null>(null);
  const [importError, setImportError] = useState<string | null>(null);
  const importCancelRef = useRef(false);

  const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);

  // Check if a track is downloaded locally (either flagged directly or matched in availableTracks pool)
  const downloadedLookup = useMemo(() => {
    const ids = new Set<string>();
    const paths = new Set<string>();
    const titleArtists = new Set<string>();
    const titles = new Set<string>();
    for (const t of availableTracks || []) {
      if (isWebShim && t.source !== 'local') continue;
      if (t.id) ids.add(t.id);
      if (t.path_or_url) paths.add(t.path_or_url);
      const nt = (t.title || '').trim().toLowerCase();
      const na = (t.artist || '').trim().toLowerCase();
      if (nt) {
        titles.add(nt);
        titleArtists.add(`${nt}|||${na}`);
      }
    }
    return { ids, paths, titleArtists, titles };
  }, [availableTracks, isWebShim]);

  const isTrackDownloaded = (track: Track): boolean => {
    if (!track) return false;
    if (!isWebShim && (track.source === 'local' || track.is_downloaded)) return true;
    if (track.id && (downloadedLookup.ids.has(track.id) || downloadedLookup.ids.has(`local_${track.id}`))) return true;
    if (track.path_or_url && downloadedLookup.paths.has(track.path_or_url)) return true;
    const nt = (track.title || '').trim().toLowerCase();
    const na = (track.artist || '').trim().toLowerCase();
    if (nt && downloadedLookup.titleArtists.has(`${nt}|||${na}`)) return true;
    if (nt && downloadedLookup.titles.has(nt)) return true;
    return false;
  };

  const selectedAlbum = albums.find(a => a.id === selectedAlbumId);
  const cleanAlbumTracks = useMemo(() => {
    return selectedAlbum ? deduplicateTracks(selectedAlbum.tracks || []) : [];
  }, [selectedAlbum]);

  const selectedAlbumDownloadedCount = useMemo(() => {
    return cleanAlbumTracks.filter(t => isTrackDownloaded(t)).length;
  }, [cleanAlbumTracks, downloadedLookup]);

  const isSelectedAlbumFullyDownloaded =
    cleanAlbumTracks.length > 0 && selectedAlbumDownloadedCount === cleanAlbumTracks.length;

  useEffect(() => {
    setAlbumFilterQuery('');
  }, [selectedAlbumId]);

  const displayedAlbumTracks = useMemo(() => {
    const q = albumFilterQuery.trim().toLowerCase();
    if (!q) return cleanAlbumTracks;
    return cleanAlbumTracks.filter(
      (t) =>
        (t.title || '').toLowerCase().includes(q) ||
        (t.artist || '').toLowerCase().includes(q)
    );
  }, [cleanAlbumTracks, albumFilterQuery]);

  const isSameTrack = (a: Track, b: Track | null): boolean => {
    if (!b) return false;
    return Boolean(
      b.id === a.id ||
        (b.path_or_url && b.path_or_url === a.path_or_url) ||
        (b.title.trim().toLowerCase() === a.title.trim().toLowerCase() &&
          b.artist.trim().toLowerCase() === a.artist.trim().toLowerCase())
    );
  };

  const isAlbumPlaying = Boolean(
    isPlaying && currentTrack && cleanAlbumTracks.some((t) => isSameTrack(t, currentTrack))
  );

  const getStackedCoverLayers = (album: UserAlbum, cleanTracks: Track[]) => {
    const rawEntries: Array<{ url: string; fallbackId: string }> = [];
    if (album.cover_art) {
      rawEntries.push({ url: album.cover_art, fallbackId: album.id });
    }
    for (const t of cleanTracks) {
      if (t.cover_art) {
        rawEntries.push({ url: t.cover_art, fallbackId: t.path_or_url || t.id });
      }
    }
    const unique: string[] = [];
    const seen = new Set<string>();
    for (const entry of rawEntries) {
      const optimized = optimizeThumbnailUrl(entry.url, entry.fallbackId);
      if (optimized && !seen.has(optimized)) {
        seen.add(optimized);
        unique.push(optimized);
        if (unique.length >= 3) break;
      }
    }
    const primaryCover = unique[0] || null;
    const layer2Cover = unique[1] || primaryCover;
    const layer3Cover = unique[2] || layer2Cover;
    return { primaryCover, layer2Cover, layer3Cover };
  };

  const selectedAlbumLayers = useMemo(() => {
    if (!selectedAlbum) return { primaryCover: null, layer2Cover: null, layer3Cover: null };
    return getStackedCoverLayers(selectedAlbum, cleanAlbumTracks);
  }, [selectedAlbum, cleanAlbumTracks]);

  const heroCoverUrl = selectedAlbumLayers.primaryCover;

  const candidateTracks = useMemo(() => {
    if (!selectedAlbum || !availableTracks) return [];
    const currentIds = new Set((selectedAlbum.tracks || []).map(t => t.id));
    const currentTitles = new Set((selectedAlbum.tracks || []).map(t => t.title.toLowerCase().trim()));
    return availableTracks.filter(t => !currentIds.has(t.id) && !currentTitles.has(t.title.toLowerCase().trim()));
  }, [selectedAlbum, availableTracks]);

  const filteredCandidates = useMemo(() => {
    if (!trackSearchQuery.trim()) return candidateTracks;
    const q = trackSearchQuery.toLowerCase().trim();
    return candidateTracks.filter(t => 
      t.title.toLowerCase().includes(q) || 
      t.artist.toLowerCase().includes(q)
    );
  }, [candidateTracks, trackSearchQuery]);

  const handleConfirmAddTracks = () => {
    if (!selectedAlbum || selectedTracksToAdd.size === 0) return;
    const toAdd = candidateTracks.filter(t => selectedTracksToAdd.has(t.id));
    onUpdateAlbum?.(selectedAlbum.id, {
      tracks: deduplicateTracks([...(selectedAlbum.tracks || []), ...toAdd])
    });
    setSelectedTracksToAdd(new Set());
    setIsAddTracksModalOpen(false);
  };

  // Drag-and-drop reordering state via Pointer Events (Tauri / WebView2 compatible)
  const [draggedIndex, setDraggedIndex] = useState<number | null>(null);
  const [dragOverIndex, setDragOverIndex] = useState<number | null>(null);
  const [albumDropPosition, setAlbumDropPosition] = useState<'above' | 'below' | 'swap' | null>(null);

  const albumDragRef = useRef<{
    startIndex: number;
    startX: number;
    startY: number;
    moved: boolean;
    overIndex: number | null;
    position: 'above' | 'below' | 'swap' | null;
  } | null>(null);
  const suppressAlbumClickIdxRef = useRef<number | null>(null);

  useEffect(() => {
    const handlePointerMove = (e: PointerEvent) => {
      const drag = albumDragRef.current;
      if (!drag) return;

      const dx = Math.abs(e.clientX - drag.startX);
      const dy = Math.abs(e.clientY - drag.startY);
      if (!drag.moved && dx < 5 && dy < 5) return;

      if (!drag.moved) {
        drag.moved = true;
        setDraggedIndex(drag.startIndex);
      }

      const el = document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null;
      const rowSlot = el?.closest('[data-album-track-idx]') as HTMLElement | null;
      const targetIdxAttr = rowSlot?.getAttribute('data-album-track-idx');

      if (rowSlot && targetIdxAttr !== null && targetIdxAttr !== undefined) {
        const targetIdx = parseInt(targetIdxAttr, 10);
        if (!isNaN(targetIdx) && targetIdx !== drag.startIndex) {
          const rect = rowSlot.getBoundingClientRect();
          const ratio = (e.clientY - rect.top) / rect.height;
          let pos: 'above' | 'below' | 'swap';
          if (ratio < 0.28) {
            pos = 'above';
          } else if (ratio > 0.72) {
            pos = 'below';
          } else {
            pos = 'swap';
          }
          drag.overIndex = targetIdx;
          drag.position = pos;
          setDragOverIndex(targetIdx);
          setAlbumDropPosition(pos);
          return;
        }
      }

      drag.overIndex = null;
      drag.position = null;
      setDragOverIndex(null);
      setAlbumDropPosition(null);
    };

    const handlePointerUp = () => {
      const drag = albumDragRef.current;
      if (!drag) return;
      albumDragRef.current = null;

      if (drag.moved) {
        suppressAlbumClickIdxRef.current = drag.startIndex;
        setTimeout(() => {
          suppressAlbumClickIdxRef.current = null;
        }, 150);

        if (drag.overIndex !== null && drag.overIndex !== drag.startIndex && selectedAlbum) {
          const from = drag.startIndex;
          const to = drag.overIndex;
          const pos = drag.position || 'swap';

          const reordered = [...cleanAlbumTracks];
          if (from >= 0 && from < reordered.length && to >= 0 && to < reordered.length) {
            if (pos === 'swap') {
              const temp = reordered[from];
              reordered[from] = reordered[to];
              reordered[to] = temp;
            } else if (pos === 'above') {
              const [movedItem] = reordered.splice(from, 1);
              const insertIdx = from < to ? to - 1 : to;
              reordered.splice(Math.max(0, Math.min(reordered.length, insertIdx)), 0, movedItem);
            } else if (pos === 'below') {
              const [movedItem] = reordered.splice(from, 1);
              const insertIdx = from < to ? to : to + 1;
              reordered.splice(Math.max(0, Math.min(reordered.length, insertIdx)), 0, movedItem);
            }

            onUpdateAlbum?.(selectedAlbum.id, { tracks: reordered });
          }
        }
      }

      setDraggedIndex(null);
      setDragOverIndex(null);
      setAlbumDropPosition(null);
    };

    window.addEventListener('pointermove', handlePointerMove);
    window.addEventListener('pointerup', handlePointerUp);
    window.addEventListener('pointercancel', handlePointerUp);

    return () => {
      window.removeEventListener('pointermove', handlePointerMove);
      window.removeEventListener('pointerup', handlePointerUp);
      window.removeEventListener('pointercancel', handlePointerUp);
    };
  }, [cleanAlbumTracks, onUpdateAlbum, selectedAlbum]);

  const handleCreateSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newTitle.trim()) return;
    onCreateAlbum(newTitle.trim(), newDesc.trim());
    setNewTitle('');
    setNewDesc('');
    setIsCreateModalOpen(false);
  };

  const handleOpenEditModal = (album: UserAlbum) => {
    setEditTitle(album.title);
    setEditDesc(album.description || '');
    setEditCoverArt(album.cover_art || '');
    setIsEditModalOpen(true);
  };

  const handleEditSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedAlbum || !editTitle.trim()) return;
    onUpdateAlbum?.(selectedAlbum.id, {
      title: editTitle.trim(),
      description: editDesc.trim(),
      cover_art: editCoverArt.trim() || null,
    });
    setIsEditModalOpen(false);
  };

  const detectedImportProvider = useMemo(
    () => detectExternalPlaylistProvider(importUrl),
    [importUrl]
  );

  const handleOpenImportModal = () => {
    importCancelRef.current = false;
    setImportUrl('');
    setImportCustomTitle('');
    setImportError(null);
    setImportPhase('idle');
    setImportPreviewMeta(null);
    setIsImporting(false);
    setIsImportModalOpen(true);
  };

  const handleCloseImportModal = () => {
    if (isImporting) {
      importCancelRef.current = true;
    }
    setIsImportModalOpen(false);
    setIsImporting(false);
    setImportPhase('idle');
  };

  const handleImportSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    const url = importUrl.trim();
    if (!url || isImporting || !onImportAlbum) return;

    importCancelRef.current = false;
    setIsImporting(true);
    setImportError(null);
    setImportPhase('fetching');
    setImportPreviewMeta(null);

    try {
      const meta = await invoke<ImportedPlaylistMetadata>('import_external_playlist', { url });
      if (importCancelRef.current) return;

      const finalTitle = (importCustomTitle || meta.title || 'Imported Album').trim();
      const total = meta.tracks.length;

      if (meta.provider === 'youtube') {
        const mappedTracks: Track[] = meta.tracks
          .filter((t) => Boolean(t.video_id))
          .map((t, idx) => ({
            id: `yt_${t.video_id}_${Date.now()}_${idx}`,
            title: t.title,
            artist: t.artist || 'YouTube',
            album: finalTitle,
            duration_secs: t.duration_secs || 210,
            path_or_url: t.video_id || '',
            cover_art: t.thumbnail || meta.cover_art || undefined,
            source: 'youtube',
          }));

        if (mappedTracks.length === 0) {
          throw new Error(
            language === 'vi'
              ? 'Không trích xuất được bài hát hợp lệ từ YouTube Playlist này.'
              : 'No playable tracks found in this YouTube Playlist.'
          );
        }

        const created = onImportAlbum(
          finalTitle,
          meta.description ||
            (language === 'vi'
              ? `Nhập từ YouTube Playlist (${mappedTracks.length} bài)`
              : `Imported from YouTube Playlist (${mappedTracks.length} tracks)`),
          mappedTracks,
          meta.cover_art || mappedTracks[0]?.cover_art || null
        );
        setIsImportModalOpen(false);
        setIsImporting(false);
        setImportPhase('idle');
        setSelectedAlbumId(created.id);
        return;
      }

      if (meta.provider === 'soundcloud') {
        const mappedTracks: Track[] = meta.tracks
          .filter((t) => Boolean(t.source_url))
          .map((t, idx) => ({
            id: `sc_${Date.now()}_${idx}`,
            title: t.title,
            artist: t.artist || 'SoundCloud',
            album: finalTitle,
            duration_secs: t.duration_secs || 210,
            path_or_url: t.source_url || '',
            cover_art: t.thumbnail || meta.cover_art || undefined,
            source: 'soundcloud',
          }));

        if (mappedTracks.length === 0) {
          throw new Error(
            language === 'vi'
              ? 'Không trích xuất được bài hát hợp lệ từ link SoundCloud này.'
              : 'No playable tracks found in this SoundCloud link.'
          );
        }

        const dedupedTracks = deduplicateTracks(mappedTracks);
        const created = onImportAlbum(
          finalTitle,
          meta.description ||
            (language === 'vi'
              ? `Nhập từ SoundCloud (${dedupedTracks.length} bài)`
              : `Imported from SoundCloud (${dedupedTracks.length} tracks)`),
          dedupedTracks,
          meta.cover_art || dedupedTracks[0]?.cover_art || null
        );
        setIsImportModalOpen(false);
        setIsImporting(false);
        setImportPhase('idle');
        setSelectedAlbumId(created.id);
        return;
      }

      // Spotify Playlist / Album -> match tracks concurrently to YouTube playback sources
      setImportPhase('matching');
      setImportPreviewMeta({
        title: finalTitle,
        coverArt: meta.cover_art,
        total,
        processed: 0,
        matched: 0,
      });

      const resolvedSlots: Array<Track | null> = new Array(total).fill(null);
      let cursor = 0;
      let processedCount = 0;
      let matchedCount = 0;
      const concurrency = Math.min(4, Math.max(1, total));

      const worker = async () => {
        while (!importCancelRef.current) {
          const idx = cursor++;
          if (idx >= total) break;
          const item = meta.tracks[idx];
          try {
            const query = `${item.title} ${item.artist}`.trim();
            const hits = await invoke<SearchResult[]>('search_online', {
              query,
              source: 'youtube',
            });
            if (importCancelRef.current) break;
            const best = await pickBestYoutubeMatchForImportedTrackNative(
              {
                title: item.title,
                artist: item.artist,
                duration_secs: item.duration_secs,
              },
              hits || []
            );
            if (best && best.url_or_id) {
              matchedCount += 1;
              resolvedSlots[idx] = {
                id: `yt_${best.url_or_id}_${Date.now()}_${idx}`,
                title: item.title,
                artist: item.artist,
                album: finalTitle,
                duration_secs: item.duration_secs || best.duration_secs || 210,
                path_or_url: best.url_or_id,
                cover_art: best.thumbnail || item.thumbnail || meta.cover_art || undefined,
                source: 'youtube',
              };
            }
          } catch {
            // Skip individual failed track search so remaining tracks continue matching
          } finally {
            processedCount += 1;
            if (!importCancelRef.current) {
              setImportPreviewMeta({
                title: finalTitle,
                coverArt: meta.cover_art,
                total,
                processed: processedCount,
                matched: matchedCount,
              });
            }
          }
        }
      };

      await Promise.all(Array.from({ length: concurrency }, () => worker()));
      if (importCancelRef.current) return;

      const matchedTracks = deduplicateTracks(
        resolvedSlots.filter((t): t is Track => t !== null)
      );

      if (matchedTracks.length === 0) {
        throw new Error(
          language === 'vi'
            ? 'Không tìm thấy nguồn phát YouTube khớp cho các bài trong Spotify này.'
            : 'Could not find matching YouTube audio sources for these Spotify tracks.'
        );
      }

      const created = onImportAlbum(
        finalTitle,
        meta.description ||
          (language === 'vi'
            ? `Nhập từ Spotify (${matchedTracks.length}/${total} bài)`
            : `Imported from Spotify (${matchedTracks.length}/${total} tracks)`),
        matchedTracks,
        meta.cover_art || matchedTracks[0]?.cover_art || null
      );
      setIsImportModalOpen(false);
      setIsImporting(false);
      setImportPhase('idle');
      setSelectedAlbumId(created.id);
    } catch (err: any) {
      if (!importCancelRef.current) {
        const msg =
          typeof err === 'string'
            ? err
            : err?.message ||
              (language === 'vi'
                ? 'Không thể nhập Album từ đường link này.'
                : 'Failed to import album from this link.');
        setImportError(msg);
      }
      setIsImporting(false);
      setImportPhase('idle');
    }
  };

  const formatTrackDuration = (seconds?: number): string => {
    if (!seconds || !Number.isFinite(seconds) || seconds <= 0) return '--:--';
    const whole = Math.floor(seconds);
    const hrs = Math.floor(whole / 3600);
    const mins = Math.floor((whole % 3600) / 60);
    const secs = whole % 60;
    if (hrs > 0) {
      return `${hrs}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
    }
    return `${mins}:${String(secs).padStart(2, '0')}`;
  };

  const formatSourceLabel = (source?: string): string => {
    switch (source) {
      case 'youtube':
        return 'YouTube';
      case 'soundcloud':
        return 'SoundCloud';
      case 'audius':
        return 'Audius';
      case 'local':
        return 'Local';
      default:
        return source ? source.charAt(0).toUpperCase() + source.slice(1) : '';
    }
  };

  const handleShufflePlayAlbum = () => {
    if (!selectedAlbum || cleanAlbumTracks.length === 0) return;
    const shuffled = [...cleanAlbumTracks];
    for (let i = shuffled.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]];
    }
    onPlayAlbum({ ...selectedAlbum, tracks: shuffled });
  };

  const formatTotalTime = (tracks: Track[]) => {
    const totalSecs = tracks.reduce((acc, t) => acc + (t.duration_secs || 0), 0);
    const mins = Math.floor(totalSecs / 60);
    if (mins >= 60) {
      const hrs = Math.floor(mins / 60);
      const remMins = mins % 60;
      return language === 'vi'
        ? remMins > 0
          ? `${hrs} giờ ${remMins} phút`
          : `${hrs} giờ`
        : remMins > 0
        ? `${hrs} hr ${remMins} min`
        : `${hrs} hr`;
    }
    return getTranslation(language, 'album.minutes', { mins });
  };

  return (
    <div className="flex-1 w-full pb-0 select-none space-y-6">
      {/* ─── MODAL TẠO ALBUM MỚI ────────────────────────────────────────── */}
      {isCreateModalOpen && (
        <div className="fixed inset-0 bg-black/80 backdrop-blur-md z-50 flex items-center justify-center p-4 animate-in fade-in duration-150">
          <div className="w-full max-w-md bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white">
            <button
              onClick={() => setIsCreateModalOpen(false)}
              className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
            >
              <X className="w-4 h-4" />
            </button>

            <div className="flex items-center gap-3 mb-4 pr-8">
              <div
                className="w-10 h-10 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0"
              >
                <FolderPlus className="w-4 h-4" />
              </div>
              <div>
                <h3 className="text-[15px] font-semibold text-white tracking-tight">
                  {getTranslation(language, 'album.modalTitle')}
                </h3>
                <p className="text-xs text-zinc-400 mt-0.5">
                  {getTranslation(language, 'album.modalSubtitle')}
                </p>
              </div>
            </div>

            <form onSubmit={handleCreateSubmit} className="space-y-4">
              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {getTranslation(language, 'album.nameLabel')} <span className="text-red-400">*</span>
                </label>
                <input
                  type="text"
                  required
                  value={newTitle}
                  onChange={(e) => setNewTitle(e.target.value)}
                  placeholder={getTranslation(language, 'album.namePlaceholder')}
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 text-xs focus:outline-none focus:border-white/30 transition-colors"
                  autoFocus
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {getTranslation(language, 'album.descLabel')}
                </label>
                <textarea
                  value={newDesc}
                  onChange={(e) => setNewDesc(e.target.value)}
                  placeholder={getTranslation(language, 'album.descPlaceholder')}
                  rows={3}
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 text-xs focus:outline-none focus:border-white/30 transition-colors resize-none"
                />
              </div>

              <div className="flex items-center justify-end gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => setIsCreateModalOpen(false)}
                  className="px-4 py-2 rounded-xl text-xs font-medium bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white transition-colors cursor-pointer"
                >
                  {getTranslation(language, 'album.cancel')}
                </button>
                <button
                  type="submit"
                  disabled={!newTitle.trim()}
                  className="px-5 py-2 rounded-xl text-xs font-semibold bg-white hover:bg-zinc-200 text-[#09090b] transition-colors cursor-pointer disabled:opacity-40"
                >
                  {getTranslation(language, 'album.submit')}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ─── MODAL NHẬP ALBUM TỪ LINK YOUTUBE / SPOTIFY ─────────────────── */}
      {isImportModalOpen && (
        <div
          className="fixed inset-0 bg-black/80 backdrop-blur-md z-50 flex items-center justify-center p-4 animate-in fade-in duration-150"
          onClick={handleCloseImportModal}
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="w-full max-w-lg bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white"
          >
            <button
              type="button"
              onClick={handleCloseImportModal}
              className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
            >
              <X className="w-4 h-4" />
            </button>

            <div className="flex items-center gap-3 mb-4 pr-8">
              <div className="w-10 h-10 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0">
                <Link2 className="w-4 h-4" style={{ color: accentColor }} />
              </div>
              <div>
                <h3 className="text-[15px] font-semibold text-white tracking-tight">
                  {language === 'vi'
                    ? 'Nhập Album từ YouTube / Spotify / SoundCloud'
                    : 'Import Album from YouTube / Spotify / SoundCloud'}
                </h3>
                <p className="text-xs text-zinc-400 mt-0.5">
                  {language === 'vi'
                    ? 'Tự động lấy tên, ảnh bìa và toàn bộ bài hát không cần đăng nhập'
                    : 'Automatically fetch cover art & tracks without signing in'}
                </p>
              </div>
            </div>

            <form onSubmit={handleImportSubmit} className="space-y-4">
              <div>
                <div className="flex items-center justify-between gap-2 mb-1.5">
                  <label className="block text-xs font-medium text-zinc-300">
                    {language === 'vi' ? 'Đường link Playlist / Album' : 'Playlist / Album URL'}{' '}
                    <span className="text-red-400">*</span>
                  </label>
                  {detectedImportProvider && (
                    <span
                      className={`text-[10px] font-semibold px-2 py-0.5 rounded-full border ${
                        detectedImportProvider === 'spotify'
                          ? 'bg-emerald-500/15 text-emerald-400 border-emerald-500/30'
                          : detectedImportProvider === 'soundcloud'
                          ? 'bg-orange-500/15 text-orange-400 border-orange-500/30'
                          : 'bg-red-500/15 text-red-400 border-red-500/30'
                      }`}
                    >
                      {detectedImportProvider === 'spotify'
                        ? language === 'vi'
                          ? 'Spotify Public (≤100 bài)'
                          : 'Spotify Public (max 100)'
                        : detectedImportProvider === 'soundcloud'
                        ? 'SoundCloud'
                        : 'YouTube Playlist'}
                    </span>
                  )}
                </div>
                <input
                  type="url"
                  required
                  autoFocus
                  disabled={isImporting}
                  value={importUrl}
                  onChange={(e) => setImportUrl(e.target.value)}
                  placeholder="https://soundcloud.com/.../sets/..., https://open.spotify.com/playlist/..., https://youtube.com/playlist?list=..."
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 text-xs focus:outline-none focus:border-white/30 transition-colors disabled:opacity-60"
                />
                <p className="text-[11px] text-zinc-500 mt-1.5 leading-relaxed">
                  {language === 'vi'
                    ? 'Hỗ trợ YouTube Playlist (tới 1.000 bài), SoundCloud Playlist / Likes / link rút gọn (tới 500 bài, phát trực tiếp) và Spotify Playlist / Album công khai (Spotify giới hạn tối đa 100 bài đầu).'
                    : 'Supports YouTube Playlists (up to 1,000 tracks), SoundCloud Playlists / Likes / shortlinks (up to 500 tracks, native playback), and public Spotify Playlists / Albums (Spotify embed caps at 100 tracks).'}
                </p>
              </div>

              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {language === 'vi'
                    ? 'Tên Album tùy chỉnh (không bắt buộc)'
                    : 'Custom Album Title (optional)'}
                </label>
                <input
                  type="text"
                  disabled={isImporting}
                  value={importCustomTitle}
                  onChange={(e) => setImportCustomTitle(e.target.value)}
                  placeholder={
                    language === 'vi'
                      ? 'Để trống sẽ giữ nguyên tên gốc từ YouTube / Spotify / SoundCloud'
                      : 'Leave empty to keep original title'
                  }
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 text-xs focus:outline-none focus:border-white/30 transition-colors disabled:opacity-60"
                />
              </div>

              {/* Live Progress Box while Fetching or Matching Spotify Tracks */}
              {isImporting && (
                <div className="p-3.5 rounded-xl bg-white/[0.04] border border-white/[0.08] space-y-2.5">
                  {importPhase === 'fetching' ? (
                    <div className="flex items-center gap-2.5 text-xs text-zinc-200">
                      <Loader2 className="w-4 h-4 animate-spin shrink-0" style={{ color: accentColor }} />
                      <span>
                        {language === 'vi'
                          ? 'Đang đọc danh sách bài hát & ảnh bìa từ liên kết...'
                          : 'Reading playlist metadata and cover art...'}
                      </span>
                    </div>
                  ) : importPreviewMeta ? (
                    <>
                      <div className="flex items-center gap-3">
                        <div className="w-11 h-11 rounded-lg overflow-hidden bg-zinc-900 border border-white/10 shrink-0 flex items-center justify-center">
                          {importPreviewMeta.coverArt ? (
                            <img
                              src={importPreviewMeta.coverArt}
                              alt={importPreviewMeta.title}
                              referrerPolicy="no-referrer"
                              className="w-full h-full object-cover"
                            />
                          ) : (
                            <Disc className="w-5 h-5 text-zinc-500" />
                          )}
                        </div>
                        <div className="min-w-0 flex-1">
                          <p className="text-xs font-semibold text-white truncate">
                            {importPreviewMeta.title}
                          </p>
                          <p className="text-[11px] text-zinc-400 mt-0.5 tabular-nums">
                            {language === 'vi'
                              ? `Đang ghép nguồn phát: ${importPreviewMeta.processed}/${importPreviewMeta.total} bài (khớp ${importPreviewMeta.matched})`
                              : `Matching audio sources: ${importPreviewMeta.processed}/${importPreviewMeta.total} tracks (${importPreviewMeta.matched} matched)`}
                          </p>
                        </div>
                      </div>
                      <div className="w-full h-1.5 rounded-full bg-white/10 overflow-hidden">
                        <div
                          className="h-full rounded-full transition-all duration-200"
                          style={{
                            width: `${
                              importPreviewMeta.total > 0
                                ? Math.round(
                                    (importPreviewMeta.processed / importPreviewMeta.total) * 100
                                  )
                                : 0
                            }%`,
                            backgroundColor: accentColor,
                          }}
                        />
                      </div>
                    </>
                  ) : null}
                </div>
              )}

              {importError && (
                <div className="p-3 rounded-xl bg-red-500/10 border border-red-500/30 text-xs text-red-300 leading-relaxed">
                  {importError}
                </div>
              )}

              <div className="flex items-center justify-end gap-2 pt-1">
                <button
                  type="button"
                  onClick={handleCloseImportModal}
                  className="px-4 py-2 rounded-xl text-xs font-medium bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white transition-colors cursor-pointer"
                >
                  {isImporting
                    ? language === 'vi'
                      ? 'Hủy nhập'
                      : 'Cancel Import'
                    : getTranslation(language, 'album.cancel')}
                </button>
                <button
                  type="submit"
                  disabled={!importUrl.trim() || isImporting}
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                  }}
                  className="px-5 py-2 rounded-xl text-xs font-semibold transition-all cursor-pointer disabled:opacity-40 inline-flex items-center gap-1.5 hover:opacity-90"
                >
                  {isImporting ? (
                    <Loader2 className="w-3.5 h-3.5 animate-spin" />
                  ) : (
                    <Link2 className="w-3.5 h-3.5" />
                  )}
                  <span>
                    {isImporting
                      ? language === 'vi'
                        ? 'Đang xử lý...'
                        : 'Importing...'
                      : language === 'vi'
                      ? 'Nhập thành Album'
                      : 'Import Album'}
                  </span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ─── MODAL CHỈNH SỬA ALBUM (TITLE, DESCRIPTION, COVER ART) ──────── */}
      {isEditModalOpen && selectedAlbum && (
        <div className="fixed inset-0 bg-black/80 backdrop-blur-md z-50 flex items-center justify-center p-4 animate-in fade-in duration-150">
          <div className="w-full max-w-lg bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative max-h-[90vh] overflow-y-auto no-scrollbar text-white">
            <button
              onClick={() => setIsEditModalOpen(false)}
              className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
            >
              <X className="w-4 h-4" />
            </button>

            <div className="flex items-center gap-3 mb-5 pr-8">
              <div
                className="w-10 h-10 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0"
              >
                <Pencil className="w-4 h-4" />
              </div>
              <div>
                <h3 className="text-[15px] font-semibold text-white tracking-tight">
                  {getTranslation(language, 'album.editModalTitle')}
                </h3>
                <p className="text-xs text-zinc-400 mt-0.5">
                  {getTranslation(language, 'album.editModalSubtitle')}
                </p>
              </div>
            </div>

            <form onSubmit={handleEditSubmit} className="space-y-4">
              {/* Cover Art Preview & Input */}
              <div>
                <label className="text-xs font-medium text-zinc-300 mb-1.5 flex items-center gap-1.5">
                  <ImageIcon className="w-3.5 h-3.5 text-zinc-400" />
                  <span>{getTranslation(language, 'album.coverArtLabel')}</span>
                </label>

                <div className="flex items-center gap-3.5 mb-2.5">
                  <div className="w-16 h-16 rounded-xl bg-[#09090c] border border-white/[0.08] overflow-hidden flex items-center justify-center flex-shrink-0">
                    {editCoverArt.trim() ? (
                      <img
                        src={editCoverArt}
                        alt="Preview"
                        onError={(e) => {
                          (e.target as HTMLImageElement).src = 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500';
                        }}
                        className="w-full h-full object-cover"
                      />
                    ) : (
                      <Disc className="w-7 h-7 text-zinc-600" />
                    )}
                  </div>
                  <div className="flex-1">
                    <input
                      type="url"
                      value={editCoverArt}
                      onChange={(e) => setEditCoverArt(e.target.value)}
                      placeholder={getTranslation(language, 'album.coverArtPlaceholder')}
                      className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white placeholder:text-zinc-500 text-xs focus:outline-none focus:border-white/30 transition-colors"
                    />
                  </div>
                </div>

                {/* Quick Pick from tracks in this album */}
                {cleanAlbumTracks.some(t => t.cover_art) && (
                  <div>
                    <span className="text-[11px] text-zinc-400 block mb-1.5">
                      {getTranslation(language, 'album.chooseFromTracks')}
                    </span>
                    <div className="flex items-center gap-2 overflow-x-auto py-1 no-scrollbar">
                      {cleanAlbumTracks
                        .filter(t => t.cover_art)
                        .slice(0, 8)
                        .map((t, idx) => (
                          <button
                            key={idx}
                            type="button"
                            onClick={() => setEditCoverArt(t.cover_art || '')}
                            className={`w-10 h-10 rounded-lg overflow-hidden border flex-shrink-0 cursor-pointer transition-colors ${
                              editCoverArt === t.cover_art ? 'border-2 border-white' : 'border-white/10 hover:border-white/40'
                            }`}
                          >
                            <img src={t.cover_art || ''} alt={t.title} className="w-full h-full object-cover" />
                          </button>
                        ))}
                    </div>
                  </div>
                )}
              </div>

              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {getTranslation(language, 'album.nameLabel')} <span className="text-red-400">*</span>
                </label>
                <input
                  type="text"
                  required
                  value={editTitle}
                  onChange={(e) => setEditTitle(e.target.value)}
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white text-xs focus:outline-none focus:border-white/30 transition-colors"
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-zinc-300 mb-1.5">
                  {getTranslation(language, 'album.descLabel')}
                </label>
                <textarea
                  value={editDesc}
                  onChange={(e) => setEditDesc(e.target.value)}
                  rows={3}
                  className="w-full px-3.5 py-2.5 rounded-xl bg-[#09090c] border border-white/[0.08] text-white text-xs focus:outline-none focus:border-white/30 transition-colors resize-none"
                />
              </div>

              <div className="flex items-center justify-end gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => setIsEditModalOpen(false)}
                  className="px-4 py-2 rounded-xl text-xs font-medium bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white transition-colors cursor-pointer"
                >
                  {getTranslation(language, 'album.cancel')}
                </button>
                <button
                  type="submit"
                  disabled={!editTitle.trim()}
                  className="px-5 py-2 rounded-xl text-xs font-semibold bg-white hover:bg-zinc-200 text-[#09090b] transition-colors cursor-pointer disabled:opacity-40"
                >
                  {getTranslation(language, 'album.saveChanges')}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ─── MODAL THÊM BÀI HÁT TỪ MÁY VÀO ALBUM NÀY ───────────────── */}
      {isAddTracksModalOpen && selectedAlbum && (
        <div
          className="fixed inset-0 bg-black/80 backdrop-blur-md z-[9999] flex items-center justify-center p-4 select-none animate-in fade-in duration-150"
          onClick={() => setIsAddTracksModalOpen(false)}
        >
          <div
            className="w-full max-w-lg bg-[#0e0e0e] border border-white/[0.08] rounded-2xl shadow-[0_24px_64px_rgba(0,0,0,0.85)] flex flex-col max-h-[85vh] overflow-hidden text-white"
            onClick={e => e.stopPropagation()}
          >
            <div className="flex items-center justify-between px-5 py-4 border-b border-white/[0.07] shrink-0">
              <div className="flex items-center gap-3 min-w-0">
                <div
                  className="w-9 h-9 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0"
                >
                  <FolderPlus className="w-4 h-4" />
                </div>
                <div className="min-w-0">
                  <h3 className="text-[15px] font-semibold text-white tracking-tight truncate">
                    {language === 'vi' ? `Thêm bài hát vào "${selectedAlbum.title}"` : `Add tracks to "${selectedAlbum.title}"`}
                  </h3>
                  <p className="text-xs text-zinc-400 mt-0.5">
                    {language === 'vi' ? 'Chọn các bài hát bạn muốn đưa vào album này' : 'Select tracks from your library to add'}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setIsAddTracksModalOpen(false)}
                className="w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer shrink-0"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-4 space-y-3 flex-1 flex flex-col min-h-0 overflow-hidden">
              <div className="flex items-center justify-between gap-2">
                <span className="text-xs text-zinc-300 font-medium tabular-nums">
                  {language === 'vi'
                    ? `Đã chọn: ${selectedTracksToAdd.size} / ${candidateTracks.length}`
                    : `Selected: ${selectedTracksToAdd.size} / ${candidateTracks.length}`}
                </span>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => setSelectedTracksToAdd(new Set(filteredCandidates.map(t => t.id)))}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-300 hover:text-white cursor-pointer transition-colors"
                  >
                    {language === 'vi' ? 'Chọn tất cả' : 'Select all'}
                  </button>
                  <button
                    type="button"
                    onClick={() => setSelectedTracksToAdd(new Set())}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-400 hover:text-white cursor-pointer transition-colors"
                  >
                    {language === 'vi' ? 'Bỏ chọn' : 'Deselect'}
                  </button>
                </div>
              </div>

              {candidateTracks.length > 3 && (
                <div className="relative">
                  <input
                    type="text"
                    value={trackSearchQuery}
                    onChange={e => setTrackSearchQuery(e.target.value)}
                    placeholder={language === 'vi' ? 'Tìm bài hát...' : 'Search tracks...'}
                    className="w-full px-3.5 py-2 bg-[#09090c] border border-white/[0.08] rounded-xl text-xs text-white placeholder:text-zinc-500 outline-none focus:border-white/30 transition-colors"
                  />
                </div>
              )}

              <div className="border border-white/[0.07] rounded-xl bg-white/[0.02] divide-y divide-white/[0.05] flex-1 overflow-y-auto no-scrollbar">
                {candidateTracks.length === 0 ? (
                  <div className="p-8 text-center text-zinc-500 text-xs">
                    {language === 'vi' ? 'Tất cả bài hát tải xuống đã có sẵn trong album này!' : 'All downloaded tracks are already in this album!'}
                  </div>
                ) : filteredCandidates.length === 0 ? (
                  <div className="p-6 text-center text-zinc-500 text-xs">
                    {language === 'vi' ? 'Không tìm thấy bài hát phù hợp' : 'No matching tracks'}
                  </div>
                ) : (
                  filteredCandidates.map(track => {
                    const isSelected = selectedTracksToAdd.has(track.id);
                    return (
                      <div
                        key={track.id}
                        onClick={() => {
                          setSelectedTracksToAdd(prev => {
                            const next = new Set(prev);
                            if (next.has(track.id)) next.delete(track.id);
                            else next.add(track.id);
                            return next;
                          });
                        }}
                        className={`px-3 py-2.5 flex items-center justify-between gap-3 cursor-pointer transition-colors ${
                          isSelected ? 'bg-white/[0.06]' : 'hover:bg-white/[0.03]'
                        }`}
                      >
                        <div className="flex items-center gap-2.5 overflow-hidden flex-1">
                          <div
                            className={`w-4 h-4 rounded border flex items-center justify-center shrink-0 transition-colors ${
                              isSelected ? 'border-white bg-white text-[#09090b]' : 'border-white/20 bg-white/[0.04]'
                            }`}
                          >
                            {isSelected && <Check className="w-3 h-3 stroke-[3]" />}
                          </div>
                          <div className="overflow-hidden flex-1">
                            <p className="text-xs font-semibold text-white truncate">{track.title}</p>
                            <p className="text-[11px] text-zinc-500 truncate">{track.artist}</p>
                          </div>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>

            <div className="px-5 py-3.5 border-t border-white/[0.07] bg-[#0b0b0f] flex items-center justify-end gap-2 shrink-0">
              <button
                type="button"
                onClick={() => setIsAddTracksModalOpen(false)}
                className="px-4 py-2 rounded-xl text-xs font-medium bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white cursor-pointer transition-colors"
              >
                {language === 'vi' ? 'Hủy' : 'Cancel'}
              </button>
              <button
                type="button"
                disabled={selectedTracksToAdd.size === 0}
                onClick={handleConfirmAddTracks}
                className="px-4 py-2 rounded-xl text-xs font-semibold bg-white hover:bg-zinc-200 text-[#09090b] transition-colors cursor-pointer disabled:opacity-40 flex items-center gap-1.5"
              >
                <FolderPlus className="w-3.5 h-3.5" />
                <span>{language === 'vi' ? `Thêm (${selectedTracksToAdd.size} bài)` : `Add (${selectedTracksToAdd.size})`}</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ─── POP-UP XÁC NHẬN XÓA ALBUM ──────────────────────────────────── */}
      {albumToDelete && (
        <div
          className="fixed inset-0 bg-black/80 backdrop-blur-md z-[9999] flex items-center justify-center p-4 select-none animate-in fade-in duration-150"
          onClick={() => setAlbumToDelete(null)}
        >
          <div
            className="w-full max-w-md bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white"
            onClick={(e) => e.stopPropagation()}
          >
            <button
              type="button"
              onClick={() => setAlbumToDelete(null)}
              className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
            >
              <X className="w-4 h-4" />
            </button>

            <div className="flex items-center gap-3 mb-4 pr-8">
              <div className="w-10 h-10 rounded-xl bg-red-500/10 border border-red-500/20 flex items-center justify-center text-red-400 shrink-0">
                <AlertTriangle className="w-5 h-5" />
              </div>
              <div>
                <h3 className="text-[15px] font-semibold text-white tracking-tight">
                  {language === 'vi' ? 'Xác nhận xóa Album' : 'Delete Album Confirmation'}
                </h3>
                <p className="text-xs text-zinc-400 mt-0.5">
                  {language === 'vi' ? 'Hành động này không thể hoàn tác' : 'This action cannot be undone'}
                </p>
              </div>
            </div>

            {/* Album Summary Card inside Pop-up */}
            <div className="p-3 rounded-xl bg-white/[0.03] border border-white/[0.07] flex items-center gap-3 mb-4">
              <div className="w-11 h-11 rounded-lg overflow-hidden bg-[#09090c] border border-white/[0.08] shrink-0 flex items-center justify-center">
                {albumToDelete.cover_art || (albumToDelete.tracks.length > 0 && albumToDelete.tracks[0].cover_art) ? (
                  <img
                    src={optimizeThumbnailUrl(
                      albumToDelete.cover_art || albumToDelete.tracks[0].cover_art || '',
                      albumToDelete.id
                    )}
                    alt={albumToDelete.title}
                    referrerPolicy="no-referrer"
                    onError={(e) => handleImageError(e, albumToDelete.id)}
                    className="w-full h-full object-cover"
                  />
                ) : (
                  <Disc className="w-5 h-5 text-zinc-500" />
                )}
              </div>
              <div className="min-w-0 flex-1">
                <p className="text-[13px] font-semibold text-white truncate">{albumToDelete.title}</p>
                <p className="text-xs text-zinc-400 mt-0.5">
                  {getTranslation(language, 'album.trackCount', {
                    count: deduplicateTracks(albumToDelete.tracks || []).length,
                  })}
                </p>
              </div>
            </div>

            <p className="text-xs text-zinc-300 leading-relaxed mb-5">
              {language === 'vi' ? (
                <>
                  Bạn có chắc chắn muốn xóa album <strong className="text-white">"{albumToDelete.title}"</strong> khỏi thư viện không?
                  <span className="block text-[11px] text-zinc-500 mt-1">
                    Lưu ý: Các bài hát đã được tải xuống máy của bạn sẽ vẫn được giữ nguyên.
                  </span>
                </>
              ) : (
                <>
                  Are you sure you want to delete the album <strong className="text-white">"{albumToDelete.title}"</strong>?
                  <span className="block text-[11px] text-zinc-500 mt-1">
                    Note: Songs already downloaded to your device will remain intact.
                  </span>
                </>
              )}
            </p>

            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setAlbumToDelete(null)}
                className="px-4 py-2 rounded-xl text-xs font-medium text-zinc-300 hover:text-white bg-white/[0.06] hover:bg-white/[0.11] transition-colors cursor-pointer"
              >
                {language === 'vi' ? 'Hủy bỏ' : 'Cancel'}
              </button>
              <button
                type="button"
                onClick={() => {
                  const idToDelete = albumToDelete.id;
                  setAlbumToDelete(null);
                  onDeleteAlbum(idToDelete);
                  if (selectedAlbumId === idToDelete) {
                    setSelectedAlbumId(null);
                  }
                }}
                className="px-4 py-2 rounded-xl text-xs font-semibold bg-red-600 hover:bg-red-500 text-white transition-colors cursor-pointer flex items-center gap-1.5"
              >
                <Trash2 className="w-3.5 h-3.5" />
                <span>{language === 'vi' ? 'Xóa Album' : 'Delete Album'}</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ─── CHI TIẾT ALBUM ĐANG CHỌN (SPOTIFY-INSPIRED) ──────────────────── */}
      {selectedAlbum ? (
        <div
          className={`relative rounded-2xl overflow-visible border transition-colors ${
            isDetailCoverHovered ? 'z-30' : 'z-10'
          } ${
            isChristmasLight
              ? 'bg-[#f7fafd] border-[#ccd9e7] shadow-[0_14px_40px_rgba(20,34,44,0.08)]'
              : isLight
              ? 'bg-[#f6f4ef] border-slate-900/[0.08] shadow-[0_14px_40px_rgba(15,23,42,0.08)]'
              : isChristmasDark
              ? 'bg-[#091712] border-[#173025] shadow-[0_20px_60px_rgba(0,0,0,0.52)]'
              : 'bg-[#07070a]/80 backdrop-blur-2xl border-white/[0.06] shadow-[0_20px_60px_rgba(0,0,0,0.65)]'
          }`}
        >
          {/* Hero Header with Ambient Cover Backdrop */}
          <div className="relative overflow-visible px-5 sm:px-7 pt-5 pb-6">
            {/* Ambient Gradient Layer */}
            <div className="absolute inset-0 pointer-events-none overflow-hidden rounded-t-2xl">
              {heroCoverUrl ? (
                <img
                  src={heroCoverUrl}
                  alt=""
                  referrerPolicy="no-referrer"
                  aria-hidden="true"
                  className={`w-full h-full object-cover scale-125 blur-3xl ${
                    isLight ? 'opacity-30 saturate-125' : 'opacity-25 saturate-125'
                  }`}
                />
              ) : (
                <div
                  className="w-full h-full"
                  style={{
                    background: isChristmasLight
                      ? `linear-gradient(180deg, ${accentColor}26 0%, #f7fafd 100%)`
                      : isLight
                      ? `linear-gradient(180deg, ${accentColor}26 0%, #f6f4ef 100%)`
                      : isChristmasDark
                      ? `linear-gradient(180deg, ${accentColor}38 0%, #091712 100%)`
                      : `linear-gradient(180deg, ${accentColor}24 0%, #07070a 100%)`,
                  }}
                />
              )}
              <div
                className={`absolute inset-0 ${
                  isChristmasLight
                    ? 'bg-gradient-to-b from-[#f7fafd]/45 via-[#f7fafd]/80 to-[#f7fafd]'
                    : isLight
                    ? 'bg-gradient-to-b from-[#f6f4ef]/45 via-[#f6f4ef]/80 to-[#f6f4ef]'
                    : isChristmasDark
                    ? 'bg-gradient-to-b from-[#06110d]/35 via-[#091712]/68 to-[#091712]'
                    : 'bg-gradient-to-b from-[#050508]/55 via-[#07070a]/82 to-[#07070a]'
                }`}
              />
            </div>

            {/* Top Back Navigation */}
            <div className="relative z-10 mb-10 sm:mb-12 flex items-center justify-between">
              <button
                type="button"
                onClick={() => setSelectedAlbumId(null)}
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full backdrop-blur-md text-xs font-medium border transition-colors cursor-pointer ${
                  isChristmasLight
                    ? 'bg-white/85 hover:bg-white text-slate-700 hover:text-slate-950 border-[#ccd9e7] shadow-sm'
                    : isLight
                    ? 'bg-white/80 hover:bg-white text-slate-700 hover:text-slate-950 border-slate-900/10 shadow-sm'
                    : isChristmasDark
                    ? 'bg-[#091712]/65 hover:bg-[#112a20]/85 text-emerald-50/90 hover:text-white border-[#1e4232]'
                    : 'bg-black/35 hover:bg-black/55 text-zinc-200 hover:text-white border-white/10'
                }`}
              >
                <ArrowLeft className="w-4 h-4" />
                <span>{getTranslation(language, 'album.backToAll')}</span>
              </button>
            </div>

            {/* Main Hero Content: Clean Square Cover -> Tilted 3-Layer Vinyl Fan on Hover */}
            <div className="relative z-10 flex flex-col sm:flex-row items-center sm:items-end gap-6 sm:gap-8">
              <div
                data-keep-dark="true"
                onClick={() => handleOpenEditModal(selectedAlbum)}
                onMouseEnter={() => setIsDetailCoverHovered(true)}
                onMouseLeave={() => setIsDetailCoverHovered(false)}
                title={language === 'vi' ? 'Nhấn để đổi ảnh bìa hoặc chỉnh sửa album' : 'Click to edit cover or album details'}
                className="relative w-48 h-48 sm:w-56 sm:h-56 lg:w-[252px] lg:h-[252px] shrink-0 group/cover cursor-pointer"
              >
                {/* Layer 3 (Back-most tilted obsidian sleeve on hover) */}
                <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#181820] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.45)] pointer-events-none z-[1] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.96] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-4 group-hover/cover:-translate-y-3 group-hover/cover:rotate-[4.5deg] group-hover/cover:scale-100">
                  {selectedAlbumLayers.layer3Cover && (
                    <img
                      src={selectedAlbumLayers.layer3Cover}
                      alt=""
                      aria-hidden="true"
                      referrerPolicy="no-referrer"
                      className="w-full h-full object-cover object-center opacity-45 brightness-75"
                    />
                  )}
                  <div className="absolute inset-0 bg-gradient-to-b from-black/20 to-black/75" />
                </div>

                {/* Layer 2 (Middle tilted obsidian sleeve on hover) */}
                <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#121219] border border-white/[0.16] shadow-[0_12px_28px_rgba(0,0,0,0.55)] pointer-events-none z-[2] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.98] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-2 group-hover/cover:-translate-y-1.5 group-hover/cover:rotate-[2.2deg] group-hover/cover:scale-100">
                  {selectedAlbumLayers.layer2Cover && (
                    <img
                      src={selectedAlbumLayers.layer2Cover}
                      alt=""
                      aria-hidden="true"
                      referrerPolicy="no-referrer"
                      className="w-full h-full object-cover object-center opacity-70 brightness-90"
                    />
                  )}
                  <div className="absolute inset-0 bg-gradient-to-b from-black/10 to-black/65" />
                </div>

                {/* Peeking Spinning Glossy Black Vinyl Record Disc with Cover Art Label */}
                <div
                  className="absolute top-0 left-1/2 -translate-x-1/2 w-[88%] aspect-square rounded-full pointer-events-none z-[5] opacity-0 translate-y-2 scale-90 transition-all duration-500 ease-out group-hover/cover:opacity-100 group-hover/cover:-translate-y-[36%] group-hover/cover:scale-100 shadow-[0_12px_32px_rgba(0,0,0,0.92)]"
                >
                  <div
                    className="spytify-vinyl-disc relative w-full h-full rounded-full overflow-hidden flex items-center justify-center"
                    style={{ backgroundColor: '#08080c' }}
                  >
                    {heroCoverUrl && (
                      <img
                        src={heroCoverUrl}
                        alt=""
                        aria-hidden="true"
                        referrerPolicy="no-referrer"
                        className="absolute inset-0 w-full h-full object-cover object-center opacity-[0.2] saturate-125 scale-105"
                      />
                    )}
                    <div
                      className="absolute inset-0 rounded-full pointer-events-none"
                      style={{
                        background:
                          'repeating-radial-gradient(circle at center, rgba(6,6,10,0.92) 0px, rgba(6,6,10,0.92) 1.5px, rgba(34,34,46,0.72) 2.5px, rgba(8,8,12,0.94) 4px)',
                      }}
                    />
                    <div className="absolute inset-[14%] rounded-full border border-white/[0.12] pointer-events-none" />
                    <div
                      className="w-[54%] h-[54%] rounded-full overflow-hidden relative flex items-center justify-center shadow-[0_0_0_2px_rgba(0,0,0,0.88),0_0_0_3px_rgba(255,255,255,0.22)]"
                      style={{
                        background: `radial-gradient(circle at 35% 30%, ${accentColor}, #14141c 88%)`,
                      }}
                    >
                      {heroCoverUrl && (
                        <img
                          src={heroCoverUrl}
                          alt=""
                          aria-hidden="true"
                          referrerPolicy="no-referrer"
                          className="absolute inset-0 w-full h-full object-cover object-center"
                        />
                      )}
                      <span className="absolute inset-[7%] rounded-full border border-white/25 pointer-events-none" />
                      <span
                        className="w-[16%] h-[16%] rounded-full ring-1 ring-white/35 shadow-inner z-10"
                        style={{ backgroundColor: '#09090c' }}
                      />
                    </div>
                  </div>
                  <div
                    className="absolute inset-0 rounded-full pointer-events-none ring-1 ring-white/20"
                    style={{
                      background:
                        'conic-gradient(from 35deg, transparent 0deg, rgba(255,255,255,0.24) 28deg, transparent 62deg, transparent 195deg, rgba(255,255,255,0.14) 225deg, transparent 262deg)',
                    }}
                  />
                </div>

                {/* Layer 1 (Front Square Outer Sleeve) */}
                <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#0e0e0e] border border-white/[0.14] z-10 shadow-[0_18px_48px_rgba(0,0,0,0.7)] transition-all duration-300 ease-out group-hover/cover:-translate-x-1 group-hover/cover:translate-y-0.5 group-hover/cover:scale-[1.01] flex items-center justify-center">
                  {heroCoverUrl ? (
                    <img
                      src={heroCoverUrl}
                      alt={selectedAlbum.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e, selectedAlbum.id)}
                      className="w-full h-full object-cover object-center"
                    />
                  ) : (
                    <Disc className="w-16 h-16" style={{ color: accentColor }} />
                  )}
                  <div className="absolute inset-y-0 left-0 w-2 bg-gradient-to-r from-white/[0.14] via-black/35 to-transparent pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                  <div className="absolute inset-x-0 top-0 h-2 bg-gradient-to-b from-black/45 to-transparent pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                  <div className="absolute inset-0 bg-gradient-to-tr from-black/25 via-transparent to-white/[0.08] pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                  <div className="absolute inset-0 opacity-0 group-hover/cover:opacity-100 bg-black/55 backdrop-blur-[2px] flex flex-col items-center justify-center gap-1.5 text-white transition-opacity">
                    <Pencil className="w-5 h-5" />
                    <span className="text-xs font-medium">
                      {language === 'vi' ? 'Đổi ảnh bìa' : 'Edit cover'}
                    </span>
                  </div>
                </div>
              </div>

              <div className="flex-1 min-w-0 w-full space-y-2 text-center sm:text-left">
                <p className={`text-xs font-semibold ${isLight ? 'text-slate-600' : 'text-white/85'}`}>
                  {getTranslation(language, 'album.userBadge')}
                </p>
                <h1
                  className={`${
                    selectedAlbum.title.length > 28
                      ? 'text-2xl sm:text-4xl'
                      : 'text-3xl sm:text-5xl lg:text-[52px]'
                  } font-black tracking-tight leading-[1.06] break-words ${
                    isLight
                      ? 'text-slate-900'
                      : 'text-white drop-shadow-[0_2px_14px_rgba(0,0,0,0.45)]'
                  }`}
                >
                  {selectedAlbum.title}
                </h1>
                {selectedAlbum.description && (
                  <p
                    className={`text-xs sm:text-sm max-w-2xl line-clamp-2 mx-auto sm:mx-0 ${
                      isLight ? 'text-slate-600' : 'text-white/70'
                    }`}
                  >
                    {selectedAlbum.description}
                  </p>
                )}
                <div
                  className={`flex flex-wrap items-center justify-center sm:justify-start gap-x-2 gap-y-1 text-xs pt-1 ${
                    isLight ? 'text-slate-600' : 'text-white/75'
                  }`}
                >
                  {currentUser && (
                    <>
                      <span className="inline-flex items-center gap-1.5">
                        {currentUser.avatar ? (
                          <img
                            src={currentUser.avatar}
                            alt={currentUser.display_name || currentUser.username}
                            className={`w-5 h-5 rounded-full object-cover ring-1 ${
                              isLight ? 'ring-slate-900/15' : 'ring-white/20'
                            }`}
                          />
                        ) : (
                          <span
                            className={`w-5 h-5 rounded-full inline-flex items-center justify-center text-[10px] font-bold ring-1 ${
                              isLight ? 'ring-slate-900/15' : 'ring-white/20'
                            }`}
                            style={{
                              backgroundColor: `${accentColor}40`,
                              color: '#ffffff',
                            }}
                          >
                            {(currentUser.display_name || currentUser.username || 'U').charAt(0).toUpperCase()}
                          </span>
                        )}
                        <span className={`font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                          {currentUser.display_name || currentUser.username}
                        </span>
                      </span>
                      <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                    </>
                  )}
                  <span>{getTranslation(language, 'album.trackCount', { count: cleanAlbumTracks.length })}</span>
                  <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                  <span>{formatTotalTime(cleanAlbumTracks)}</span>
                  {isSelectedAlbumFullyDownloaded ? (
                    <>
                      <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                      <span
                        className={`w-4 h-4 rounded-full inline-flex items-center justify-center shrink-0 ${
                          isLight ? 'bg-emerald-600 text-white' : 'bg-emerald-500 text-black'
                        }`}
                        title={
                          language === 'vi'
                            ? `Toàn bộ ${cleanAlbumTracks.length} bài hát đã tải về máy`
                            : `All ${cleanAlbumTracks.length} tracks downloaded`
                        }
                      >
                        <Check className="w-2.5 h-2.5 stroke-[3]" />
                      </span>
                    </>
                  ) : selectedAlbumDownloadedCount > 0 ? (
                    <>
                      <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                      <span
                        className={`inline-flex items-center gap-1 font-medium tabular-nums ${
                          isLight ? 'text-emerald-700' : 'text-emerald-400'
                        }`}
                        title={
                          language === 'vi'
                            ? `Đã tải ${selectedAlbumDownloadedCount}/${cleanAlbumTracks.length} bài hát`
                            : `Downloaded ${selectedAlbumDownloadedCount}/${cleanAlbumTracks.length} tracks`
                        }
                      >
                        <CheckCircle2 className="w-3.5 h-3.5" />
                        <span>{selectedAlbumDownloadedCount}/{cleanAlbumTracks.length}</span>
                      </span>
                    </>
                  ) : null}
                </div>
              </div>
            </div>
          </div>

          {/* Action Bar (Play Circle + Clean Icon Controls + Search) */}
          <div className="px-5 sm:px-7 py-4 flex items-center justify-between gap-3 flex-wrap bg-transparent">
            <div className="flex items-center gap-2.5 sm:gap-3.5">
              {/* Primary Circular Play/Pause Button */}
              <button
                type="button"
                onClick={() => {
                  if (isAlbumPlaying) {
                    onTogglePlay();
                  } else {
                    onPlayAlbum({ ...selectedAlbum, tracks: cleanAlbumTracks });
                  }
                }}
                disabled={cleanAlbumTracks.length === 0}
                style={{
                  backgroundColor: accentColor,
                  color: getContrastTextColor(accentColor),
                }}
                title={
                  isAlbumPlaying
                    ? language === 'vi'
                      ? 'Tạm dừng'
                      : 'Pause'
                    : getTranslation(language, 'album.playAll')
                }
                className={`w-12 h-12 sm:w-14 sm:h-14 rounded-full flex items-center justify-center hover:scale-105 active:scale-95 transition-transform cursor-pointer disabled:opacity-40 disabled:hover:scale-100 ${
                  isLight
                    ? 'shadow-[0_8px_22px_rgba(15,23,42,0.16)]'
                    : 'shadow-[0_8px_24px_rgba(0,0,0,0.45)]'
                }`}
              >
                {isAlbumPlaying ? (
                  <Pause className="w-5 h-5 sm:w-6 sm:h-6 fill-current" />
                ) : (
                  <Play className="w-5 h-5 sm:w-6 sm:h-6 fill-current ml-0.5" />
                )}
              </button>

              {/* Shuffle Play */}
              <button
                type="button"
                onClick={handleShufflePlayAlbum}
                disabled={cleanAlbumTracks.length === 0}
                title={language === 'vi' ? 'Phát ngẫu nhiên' : 'Shuffle play'}
                className={`w-10 h-10 rounded-full flex items-center justify-center transition-colors cursor-pointer disabled:opacity-35 ${
                  isChristmasLight
                    ? 'text-slate-600 hover:text-slate-950 hover:bg-[#e2ebf4]'
                    : isLight
                    ? 'text-slate-600 hover:text-slate-950 hover:bg-slate-900/[0.06]'
                    : isChristmasDark
                    ? 'text-emerald-100/70 hover:text-white hover:bg-[#143024]'
                    : 'text-zinc-400 hover:text-white hover:bg-white/[0.07]'
                }`}
              >
                <Shuffle className="w-5 h-5" />
              </button>

              {/* Download Album Circular Icon Button */}
              {onDownloadAlbum && (
                downloadingAlbumId === selectedAlbum.id ? (
                  <button
                    type="button"
                    onClick={() => onCancelDownloadAlbum?.(selectedAlbum.id)}
                    className={`w-9 h-9 rounded-full border flex items-center justify-center animate-pulse cursor-pointer transition-colors ${
                      isLight
                        ? 'bg-rose-50 hover:bg-rose-100 text-rose-600 border-rose-300'
                        : 'bg-rose-500/20 hover:bg-rose-500/30 text-rose-400 border-rose-500/40'
                    }`}
                    title={language === 'vi' ? 'Dừng tải album' : 'Stop downloading album'}
                  >
                    <Square className="w-3.5 h-3.5 fill-current" />
                  </button>
                ) : isSelectedAlbumFullyDownloaded ? (
                  <div
                    className={`w-9 h-9 rounded-full flex items-center justify-center shadow-sm ${
                      isLight ? 'bg-emerald-600 text-white' : 'bg-emerald-500 text-black'
                    }`}
                    title={
                      language === 'vi'
                        ? 'Toàn bộ bài hát trong album đã tải về máy'
                        : 'All tracks in this album are downloaded'
                    }
                  >
                    <Check className="w-4 h-4 stroke-[3]" />
                  </div>
                ) : (
                  <button
                    type="button"
                    onClick={() => onDownloadAlbum({ ...selectedAlbum, tracks: cleanAlbumTracks })}
                    disabled={
                      cleanAlbumTracks.length === 0 ||
                      Boolean(downloadingTrackIds && cleanAlbumTracks.some((t) => downloadingTrackIds.has(t.id)))
                    }
                    className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer disabled:opacity-40 ${
                      isChristmasLight
                        ? 'bg-white/85 hover:bg-white border-[#ccd9e7] hover:border-[#9eb7cf] text-slate-700 hover:text-slate-950 shadow-sm'
                        : isLight
                        ? 'bg-white/75 hover:bg-white border-slate-900/12 hover:border-slate-900/25 text-slate-700 hover:text-slate-950 shadow-sm'
                        : isChristmasDark
                        ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/80 hover:text-white hover:bg-[#143024]'
                        : 'border-white/20 hover:border-white/50 text-zinc-300 hover:text-white hover:bg-white/[0.06]'
                    }`}
                    title={
                      downloadingTrackIds && cleanAlbumTracks.some((t) => downloadingTrackIds.has(t.id))
                        ? language === 'vi'
                          ? 'Đang tải album...'
                          : 'Downloading album...'
                        : selectedAlbumDownloadedCount > 0
                        ? language === 'vi'
                          ? `Tải nốt ${cleanAlbumTracks.length - selectedAlbumDownloadedCount} bài về máy`
                          : `Download remaining ${cleanAlbumTracks.length - selectedAlbumDownloadedCount} tracks`
                        : language === 'vi'
                        ? 'Tải xuống album về máy'
                        : 'Download album to device'
                    }
                  >
                    {downloadingTrackIds && cleanAlbumTracks.some((t) => downloadingTrackIds.has(t.id)) ? (
                      <Loader2 className="w-4 h-4 animate-spin" style={{ color: accentColor }} />
                    ) : (
                      <ArrowDownCircle className="w-5 h-5" />
                    )}
                  </button>
                )
              )}

              {/* Add Tracks */}
              <button
                type="button"
                onClick={() => {
                  setSelectedTracksToAdd(new Set());
                  setTrackSearchQuery('');
                  setIsAddTracksModalOpen(true);
                }}
                title={language === 'vi' ? 'Thêm bài hát vào album' : 'Add tracks to album'}
                className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                  isChristmasLight
                    ? 'bg-white/85 hover:bg-white border-[#ccd9e7] hover:border-[#9eb7cf] text-slate-700 hover:text-slate-950 shadow-sm'
                    : isLight
                    ? 'bg-white/75 hover:bg-white border-slate-900/12 hover:border-slate-900/25 text-slate-700 hover:text-slate-950 shadow-sm'
                    : isChristmasDark
                    ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/80 hover:text-white hover:bg-[#143024]'
                    : 'border-white/15 hover:border-white/40 text-zinc-300 hover:text-white hover:bg-white/[0.06]'
                }`}
              >
                <FolderPlus className="w-4 h-4" />
              </button>

              {/* Edit Album */}
              <button
                type="button"
                onClick={() => handleOpenEditModal(selectedAlbum)}
                title={getTranslation(language, 'album.editAlbum')}
                className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                  isChristmasLight
                    ? 'bg-white/85 hover:bg-white border-[#ccd9e7] hover:border-[#9eb7cf] text-slate-700 hover:text-slate-950 shadow-sm'
                    : isLight
                    ? 'bg-white/75 hover:bg-white border-slate-900/12 hover:border-slate-900/25 text-slate-700 hover:text-slate-950 shadow-sm'
                    : isChristmasDark
                    ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/80 hover:text-white hover:bg-[#143024]'
                    : 'border-white/15 hover:border-white/40 text-zinc-300 hover:text-white hover:bg-white/[0.06]'
                }`}
              >
                <Pencil className="w-4 h-4" />
              </button>

              {/* Delete Album */}
              <button
                type="button"
                onClick={() => setAlbumToDelete(selectedAlbum)}
                title={getTranslation(language, 'album.deleteTitle')}
                className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                  isChristmasLight
                    ? 'bg-white/85 border-[#ccd9e7] hover:border-red-500/40 text-slate-600 hover:text-red-600 hover:bg-red-50 shadow-sm'
                    : isLight
                    ? 'bg-white/75 border-slate-900/12 hover:border-red-500/40 text-slate-600 hover:text-red-600 hover:bg-red-50 shadow-sm'
                    : isChristmasDark
                    ? 'border-[#1e4232] hover:border-red-500/45 text-emerald-100/65 hover:text-red-400 hover:bg-red-500/10'
                    : 'border-white/15 hover:border-red-500/40 text-zinc-400 hover:text-red-400 hover:bg-red-500/10'
                }`}
              >
                <Trash2 className="w-4 h-4" />
              </button>
            </div>

            {/* Right In-Album Search Box */}
            {cleanAlbumTracks.length > 0 && (
              <div className="relative w-44 sm:w-56">
                <Search
                  className={`w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none ${
                    isLight ? 'text-slate-400' : isChristmasDark ? 'text-emerald-200/50' : 'text-zinc-400'
                  }`}
                />
                <input
                  type="text"
                  value={albumFilterQuery}
                  onChange={(e) => setAlbumFilterQuery(e.target.value)}
                  placeholder={language === 'vi' ? 'Tìm trong album...' : 'Search in album...'}
                  className={`w-full pl-8 pr-7 py-1.5 rounded-full border text-xs outline-none transition-colors ${
                    isChristmasLight
                      ? 'bg-white/90 hover:bg-white focus:bg-white border-[#ccd9e7] focus:border-[#7da0c4] text-slate-900 placeholder:text-slate-500 shadow-sm'
                      : isLight
                      ? 'bg-white/85 hover:bg-white focus:bg-white border-slate-900/12 focus:border-slate-900/30 text-slate-900 placeholder:text-slate-500 shadow-sm'
                      : isChristmasDark
                      ? 'bg-[#0e221a]/85 hover:bg-[#132d22] focus:bg-[#153326] border-[#1e4232] focus:border-emerald-400/40 text-white placeholder:text-emerald-100/45'
                      : 'bg-white/[0.06] hover:bg-white/[0.09] focus:bg-white/[0.11] border-white/[0.08] focus:border-white/25 text-white placeholder:text-zinc-500'
                  }`}
                />
                {albumFilterQuery && (
                  <button
                    type="button"
                    onClick={() => setAlbumFilterQuery('')}
                    aria-label={language === 'vi' ? 'Xóa tìm kiếm' : 'Clear search'}
                    className={`absolute right-2 top-1/2 -translate-y-1/2 p-0.5 cursor-pointer ${
                      isLight ? 'text-slate-400 hover:text-slate-800' : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    <X className="w-3.5 h-3.5" />
                  </button>
                )}
              </div>
            )}
          </div>

          {/* Borderless Spotify-style Track Table */}
          <div className="px-2 sm:px-5 pb-6">
            {cleanAlbumTracks.length === 0 ? (
              <div
                className={`text-center py-12 border rounded-2xl p-6 space-y-3 ${
                  isChristmasLight
                    ? 'bg-white/75 border-[#ccd9e7]'
                    : isLight
                    ? 'bg-white/60 border-slate-900/[0.08]'
                    : isChristmasDark
                    ? 'bg-[#0d2018]/65 border-[#183428]'
                    : 'bg-white/[0.02] border-white/[0.06]'
                }`}
              >
                <Disc
                  className={`w-10 h-10 mx-auto ${
                    isLight ? 'text-slate-400' : isChristmasDark ? 'text-emerald-400/50' : 'text-zinc-600'
                  }`}
                />
                <p className={`text-xs font-bold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'album.noTracks')}
                </p>
                <p
                  className={`text-[11px] max-w-sm mx-auto ${
                    isLight ? 'text-slate-600' : isChristmasDark ? 'text-emerald-100/60' : 'text-zinc-500'
                  }`}
                >
                  {getTranslation(language, 'album.noTracksHint')}
                </p>
                <button
                  type="button"
                  onClick={() => {
                    setSelectedTracksToAdd(new Set());
                    setTrackSearchQuery('');
                    setIsAddTracksModalOpen(true);
                  }}
                  className={`inline-flex items-center gap-1.5 px-4 py-2 rounded-full text-xs font-semibold transition-colors cursor-pointer ${
                    isLight
                      ? 'bg-slate-900 text-white hover:bg-slate-800'
                      : 'bg-white text-[#09090b] hover:bg-zinc-200'
                  }`}
                >
                  <FolderPlus className="w-3.5 h-3.5" />
                  <span>{language === 'vi' ? 'Thêm bài hát' : 'Add Tracks'}</span>
                </button>
              </div>
            ) : displayedAlbumTracks.length === 0 ? (
              <div className={`text-center py-10 text-xs ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                {language === 'vi' ? 'Không tìm thấy bài hát phù hợp' : 'No matching tracks found'}
              </div>
            ) : (
              (() => {
                const isDragEnabled = !albumFilterQuery.trim();
                return (
                  <div>
                    {/* Sticky-feel Column Header Row */}
                    <div
                      className={`grid grid-cols-[16px_26px_minmax(0,1fr)_28px_44px_32px] md:grid-cols-[18px_30px_minmax(0,1fr)_96px_96px_52px_88px] items-center gap-2 sm:gap-3 px-2.5 sm:px-3 pb-2 mb-1.5 border-b text-[11px] font-medium uppercase tracking-wider ${
                        isChristmasLight
                          ? 'border-[#ccd9e7] text-slate-500'
                          : isLight
                          ? 'border-slate-900/10 text-slate-500'
                          : isChristmasDark
                          ? 'border-[#183428] text-emerald-100/55'
                          : 'border-white/[0.08] text-zinc-400'
                      }`}
                    >
                      <span aria-hidden="true" />
                      <span className="text-center">#</span>
                      <span>{language === 'vi' ? 'Tiêu đề' : 'Title'}</span>
                      <span className="hidden md:block">{language === 'vi' ? 'Nguồn' : 'Source'}</span>
                      <span aria-hidden="true" />
                      <span className="flex justify-end" title={language === 'vi' ? 'Thời lượng' : 'Duration'}>
                        <Clock3 className="w-3.5 h-3.5" />
                      </span>
                      <span aria-hidden="true" />
                    </div>

                    {/* Track Rows */}
                    <div className="space-y-0.5">
                      {displayedAlbumTracks.map((track, idx) => {
                        const isCurrent = isSameTrack(track, currentTrack);
                        const downloaded = isTrackDownloaded(track);
                        const isDownloadingThis = Boolean(downloadingTrackIds?.has(track.id));

                        return (
                          <div
                            key={track.id}
                            data-album-track-idx={isDragEnabled ? idx : undefined}
                            onPointerDown={(e) => {
                              if (!isDragEnabled) return;
                              const target = e.target as HTMLElement;
                              if (target.closest('button, a, input')) return;
                              albumDragRef.current = {
                                startIndex: idx,
                                startX: e.clientX,
                                startY: e.clientY,
                                moved: false,
                                overIndex: null,
                                position: null,
                              };
                            }}
                            className={`grid grid-cols-[16px_26px_minmax(0,1fr)_28px_44px_32px] md:grid-cols-[18px_30px_minmax(0,1fr)_96px_96px_52px_88px] items-center gap-2 sm:gap-3 px-2.5 sm:px-3 py-2 rounded-lg group transition-colors relative select-none ${
                              isDragEnabled ? 'cursor-grab active:cursor-grabbing' : ''
                            } ${
                              draggedIndex === idx ? 'opacity-30 scale-[0.98] pointer-events-none' : ''
                            } ${
                              dragOverIndex === idx && albumDropPosition === 'swap'
                                ? isLight
                                  ? 'bg-slate-900/10 ring-1 ring-slate-900/25'
                                  : 'bg-white/15 ring-1 ring-white/50'
                                : isCurrent
                                ? isChristmasLight
                                  ? 'bg-[#d7e3f0]/75'
                                  : isLight
                                  ? 'bg-slate-900/[0.07]'
                                  : isChristmasDark
                                  ? 'bg-[#143024]/80'
                                  : 'bg-white/[0.08]'
                                : isChristmasLight
                                ? 'hover:bg-[#e2ebf4]/70'
                                : isLight
                                ? 'hover:bg-slate-900/[0.045]'
                                : isChristmasDark
                                ? 'hover:bg-[#11281e]/75'
                                : 'hover:bg-white/[0.06]'
                            }`}
                          >
                            {/* Drag indicators */}
                            {dragOverIndex === idx && albumDropPosition === 'above' && (
                              <div
                                className={`absolute top-0 left-0 right-0 h-[2px] rounded-t-lg z-20 pointer-events-none ${
                                  isLight ? 'bg-slate-900' : 'bg-white'
                                }`}
                              />
                            )}
                            {dragOverIndex === idx && albumDropPosition === 'below' && (
                              <div
                                className={`absolute bottom-0 left-0 right-0 h-[2px] rounded-b-lg z-20 pointer-events-none ${
                                  isLight ? 'bg-slate-900' : 'bg-white'
                                }`}
                              />
                            )}
                            {dragOverIndex === idx && albumDropPosition === 'swap' && (
                              <div
                                className={`absolute top-1.5 right-2.5 px-2 py-0.5 rounded-md border text-[10px] font-medium flex items-center gap-1 z-20 pointer-events-none shadow-md ${
                                  isLight
                                    ? 'bg-slate-900 border-slate-700 text-white'
                                    : 'bg-white/[0.14] border-white/25 text-zinc-100'
                                }`}
                              >
                                <span>⇄ Đổi vị trí</span>
                              </div>
                            )}

                            {/* Cell 1: Drag Handle */}
                            <div
                              onPointerDown={(e) => {
                                if (!isDragEnabled) return;
                                e.stopPropagation();
                                albumDragRef.current = {
                                  startIndex: idx,
                                  startX: e.clientX,
                                  startY: e.clientY,
                                  moved: false,
                                  overIndex: null,
                                  position: null,
                                };
                              }}
                              className={`flex items-center justify-center touch-none transition-opacity ${
                                isDragEnabled
                                  ? isLight
                                    ? 'cursor-grab active:cursor-grabbing text-slate-400 hover:text-slate-800 opacity-35 group-hover:opacity-100'
                                    : 'cursor-grab active:cursor-grabbing text-zinc-500 hover:text-white opacity-25 group-hover:opacity-100'
                                  : 'opacity-0 pointer-events-none'
                              }`}
                              title={
                                isDragEnabled
                                  ? language === 'vi'
                                    ? 'Kéo thả để đổi vị trí bài hát'
                                    : 'Drag to reorder'
                                  : undefined
                              }
                            >
                              <GripVertical className="w-3.5 h-3.5 pointer-events-none" />
                            </div>

                            {/* Cell 2: # / Equalizer / Play-Pause on Hover */}
                            <div
                              onClick={() => {
                                if (suppressAlbumClickIdxRef.current === idx) return;
                                if (isCurrent) {
                                  onTogglePlay();
                                } else {
                                  onPlayTrack(track, cleanAlbumTracks);
                                }
                              }}
                              className="flex items-center justify-center cursor-pointer"
                            >
                              {isCurrent && isPlaying ? (
                                <>
                                  <div className="flex items-end justify-center gap-[2px] h-3.5 group-hover:hidden">
                                    <span
                                      className="w-[2.5px] rounded-full animate-[pulse_0.8s_ease-in-out_infinite] h-3.5"
                                      style={{ backgroundColor: accentColor }}
                                    />
                                    <span
                                      className="w-[2.5px] rounded-full animate-[pulse_1.2s_ease-in-out_infinite_200ms] h-2"
                                      style={{ backgroundColor: accentColor }}
                                    />
                                    <span
                                      className="w-[2.5px] rounded-full animate-[pulse_0.9s_ease-in-out_infinite_400ms] h-3"
                                      style={{ backgroundColor: accentColor }}
                                    />
                                  </div>
                                  <Pause
                                    className={`w-3.5 h-3.5 fill-current hidden group-hover:block ${
                                      isLight ? 'text-slate-900' : 'text-white'
                                    }`}
                                  />
                                </>
                              ) : (
                                <>
                                  <span
                                    className={`text-xs tabular-nums group-hover:hidden ${
                                      isCurrent
                                        ? 'font-bold'
                                        : isLight
                                        ? 'text-slate-500'
                                        : 'text-zinc-400'
                                    }`}
                                    style={{ color: isCurrent ? accentColor : undefined }}
                                  >
                                    {idx + 1}
                                  </span>
                                  <Play
                                    className={`w-3.5 h-3.5 fill-current hidden group-hover:block ml-0.5 ${
                                      isLight ? 'text-slate-900' : 'text-white'
                                    }`}
                                  />
                                </>
                              )}
                            </div>

                            {/* Cell 3: Thumbnail + Title & Artist */}
                            <div
                              onClick={() => {
                                if (suppressAlbumClickIdxRef.current === idx) return;
                                if (isCurrent) {
                                  onTogglePlay();
                                } else {
                                  onPlayTrack(track, cleanAlbumTracks);
                                }
                              }}
                              className="flex items-center gap-3 min-w-0 cursor-pointer"
                            >
                              <div
                                className={`w-10 h-10 rounded-md overflow-hidden shrink-0 flex items-center justify-center ${
                                  isLight ? 'bg-slate-200/80' : 'bg-zinc-900'
                                }`}
                              >
                                {track.cover_art ? (
                                  <img
                                    src={optimizeThumbnailUrl(track.cover_art, track.path_or_url || track.id)}
                                    alt={track.title}
                                    referrerPolicy="no-referrer"
                                    onError={(e) => handleImageError(e, track.path_or_url || track.id)}
                                    className="w-full h-full object-cover"
                                  />
                                ) : (
                                  <Music className={`w-4 h-4 ${isLight ? 'text-slate-500' : 'text-zinc-600'}`} />
                                )}
                              </div>
                              <div className="min-w-0 flex-1">
                                <p
                                  className={`text-[13.5px] font-medium truncate leading-snug ${
                                    isCurrent ? '' : isLight ? 'text-slate-900' : 'text-white'
                                  }`}
                                  style={isCurrent ? { color: accentColor } : undefined}
                                >
                                  {track.title}
                                </p>
                                <p
                                  className={`text-xs truncate leading-snug ${
                                    isLight
                                      ? 'text-slate-600 group-hover:text-slate-900'
                                      : 'text-zinc-400 group-hover:text-zinc-300'
                                  }`}
                                >
                                  {track.artist}
                                </p>
                              </div>
                            </div>

                            {/* Cell 4: Source (desktop+) */}
                            <span
                              className={`hidden md:block text-xs truncate ${
                                isLight ? 'text-slate-600' : 'text-zinc-400'
                              }`}
                            >
                              {formatSourceLabel(track.source)}
                            </span>

                            {/* Cell 5: Single Centered Download Status Icon */}
                            <div className="flex items-center justify-center">
                              {downloaded ? (
                                <span
                                  className={`inline-flex items-center gap-1.5 text-[10px] font-mono font-bold tracking-wide ${
                                    isLight ? 'text-emerald-700' : 'text-emerald-400'
                                  }`}
                                  title={
                                    language === 'vi'
                                      ? 'Đã tải về máy (Offline Lossless)'
                                      : 'Downloaded (Offline Lossless)'
                                  }
                                >
                                  <span
                                    className={`w-[18px] h-[18px] rounded-full inline-flex items-center justify-center shrink-0 ${
                                      isLight ? 'bg-emerald-600 text-white' : 'bg-emerald-500 text-black'
                                    }`}
                                  >
                                    <Check className="w-3 h-3 stroke-[3]" />
                                  </span>
                                  <span className="hidden md:inline uppercase">LOSSLESS</span>
                                </span>
                              ) : isDownloadingThis ? (
                                <Loader2 className="w-4 h-4 animate-spin shrink-0" style={{ color: accentColor }} />
                              ) : onDownloadTrack ? (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    onDownloadTrack(track);
                                  }}
                                  title={language === 'vi' ? 'Tải về máy' : 'Download track'}
                                  className={`w-7 h-7 rounded-full inline-flex items-center justify-center opacity-75 sm:opacity-0 sm:group-hover:opacity-100 focus:opacity-100 transition-all cursor-pointer ${
                                    isLight
                                      ? 'text-slate-500 hover:text-slate-950 hover:bg-slate-900/[0.07]'
                                      : 'text-zinc-500 hover:text-white hover:bg-white/10'
                                  }`}
                                >
                                  <ArrowDownCircle className="w-4 h-4" />
                                </button>
                              ) : null}
                            </div>

                            {/* Cell 6: Duration */}
                            <span
                              className={`text-right text-xs tabular-nums ${
                                isLight ? 'text-slate-600' : 'text-zinc-400'
                              }`}
                            >
                              {isTrackLiveBroadcast(track) ? (
                                <span className="inline-flex justify-end">
                                  <SourceBadge kind="live" label="LIVE" size="sm" />
                                </span>
                              ) : (
                                formatTrackDuration(track.duration_secs)
                              )}
                            </span>

                            {/* Cell 7: Row Actions */}
                            <div className="flex items-center justify-end gap-0.5 opacity-100 sm:opacity-0 sm:group-hover:opacity-100 focus-within:opacity-100 transition-opacity">
                              {onPlayNext && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    onPlayNext(track);
                                  }}
                                  title={language === 'vi' ? 'Phát tiếp theo (đầu hàng chờ)' : 'Play next'}
                                  className={`hidden md:inline-flex p-1.5 rounded-md transition-colors cursor-pointer ${
                                    isLight
                                      ? 'text-slate-500 hover:text-slate-950 hover:bg-slate-900/[0.07]'
                                      : 'text-zinc-400 hover:text-white hover:bg-white/10'
                                  }`}
                                >
                                  <ListStart className="w-3.5 h-3.5" />
                                </button>
                              )}
                              {onAddToQueue && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    onAddToQueue(track);
                                  }}
                                  title={language === 'vi' ? 'Thêm vào hàng chờ' : 'Add to queue'}
                                  className={`hidden md:inline-flex p-1.5 rounded-md transition-colors cursor-pointer ${
                                    isLight
                                      ? 'text-slate-500 hover:text-slate-950 hover:bg-slate-900/[0.07]'
                                      : 'text-zinc-400 hover:text-white hover:bg-white/10'
                                  }`}
                                >
                                  <ListPlus className="w-3.5 h-3.5" />
                                </button>
                              )}
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  onRemoveTrackFromAlbum(selectedAlbum.id, track.id);
                                }}
                                className={`p-1.5 rounded-md transition-colors cursor-pointer ${
                                  isLight
                                    ? 'text-slate-500 hover:text-red-600 hover:bg-red-50'
                                    : 'text-zinc-500 hover:text-red-400 hover:bg-red-500/10'
                                }`}
                                title={getTranslation(language, 'album.removeTrack')}
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                );
              })()
            )}
          </div>
        </div>
      ) : (
        /* ─── DANH SÁCH TẤT CẢ ALBUM ────────────────────────────────────────── */
        <div data-tour="albums-view" className="space-y-6">
          <div
            className={`flex items-center justify-between pb-3 border-b ${
              isChristmasLight
                ? 'border-[#ccd9e7]'
                : isLight
                ? 'border-slate-900/10'
                : isChristmasDark
                ? 'border-[#173025]'
                : 'border-[#161620]'
            }`}
          >
            <div>
              <h1
                className={`text-xl font-bold tracking-tight flex items-center gap-2 ${
                  isLight ? 'text-slate-900' : 'text-white'
                }`}
              >
                <Layers className="w-5 h-5" style={{ color: accentColor }} />
                {getTranslation(language, 'album.title')}
              </h1>
              <p
                className={`text-xs mt-0.5 font-mono ${
                  isLight ? 'text-slate-500' : isChristmasDark ? 'text-emerald-100/55' : 'text-[#777]'
                }`}
              >
                {getTranslation(language, 'album.subtitle')}
              </p>
            </div>

            <div className="flex items-center gap-2.5 flex-wrap">
              {onImportAlbum && !isWebShim && (
                <button
                  type="button"
                  onClick={handleOpenImportModal}
                  className={`px-3.5 py-2 rounded-xl text-xs font-semibold border transition-colors cursor-pointer flex items-center gap-2 ${
                    isChristmasLight
                      ? 'bg-white/90 hover:bg-white text-slate-800 border-[#ccd9e7] shadow-sm'
                      : isLight
                      ? 'bg-white/85 hover:bg-white text-slate-800 border-slate-900/12 shadow-sm'
                      : isChristmasDark
                      ? 'bg-[#0e221a] hover:bg-[#153326] text-white border-[#1e4232]'
                      : 'bg-white/[0.06] hover:bg-white/[0.12] text-white border-white/[0.1]'
                  }`}
                  title={
                    language === 'vi'
                      ? 'Dán link YouTube Playlist, Spotify Playlist/Album hoặc SoundCloud để lưu nhanh thành Album'
                      : 'Paste a YouTube, Spotify, or SoundCloud link to import as an Album'
                  }
                >
                  <Link2 className="w-3.5 h-3.5" style={{ color: accentColor }} />
                  <span>{language === 'vi' ? 'Nhập' : 'Import'}</span>
                  <span className="inline-flex items-center gap-1.5 opacity-90">
                    <YoutubeIcon className="w-3.5 h-3.5" />
                    <SpotifyIcon className="w-3.5 h-3.5" />
                    <SoundCloudIcon className="w-3.5 h-3.5" />
                    <AudiusIcon className="w-3.5 h-3.5" />
                  </span>
                </button>
              )}

              <button
                onClick={() => setIsCreateModalOpen(true)}
                style={{
                  backgroundColor: accentColor,
                  color: getContrastTextColor(accentColor),
                  boxShadow: `0 0 12px ${accentColor}40`,
                }}
                className="px-4 py-2 rounded-xl text-xs font-bold transition-all cursor-pointer flex items-center gap-2 hover:opacity-90"
              >
                <Plus className="w-4 h-4" />
                <span>{getTranslation(language, 'album.createNew')}</span>
              </button>
            </div>
          </div>

          {albums.length === 0 ? (
            <div
              className={`text-center py-16 border rounded-2xl p-8 space-y-3 ${
                isChristmasLight
                  ? 'bg-[#f7fafd] border-[#ccd9e7]'
                  : isLight
                  ? 'bg-[#f6f4ef] border-slate-900/[0.08]'
                  : isChristmasDark
                  ? 'bg-[#091712] border-[#173025]'
                  : 'bg-[#08080a] border-[#161620]'
              }`}
            >
              <div
                className={`w-14 h-14 rounded-2xl border flex items-center justify-center mx-auto shadow-sm ${
                  isChristmasLight
                    ? 'bg-white border-[#ccd9e7]'
                    : isLight
                    ? 'bg-white border-slate-900/10'
                    : isChristmasDark
                    ? 'bg-[#10261d] border-[#1e4232]'
                    : 'bg-[#141414] border-[#222]'
                }`}
                style={{ color: accentColor }}
              >
                <FolderPlus className="w-6 h-6" />
              </div>
              <h3 className={`text-sm font-bold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                {getTranslation(language, 'album.empty')}
              </h3>
              <p className={`text-xs max-w-sm mx-auto ${isLight ? 'text-slate-600' : 'text-[#777]'}`}>
                {getTranslation(language, 'album.emptyDesc')}
              </p>
              <div className="pt-2">
                <button
                  onClick={() => setIsCreateModalOpen(true)}
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                  }}
                  className="px-5 py-2.5 rounded-xl font-bold text-xs uppercase tracking-wider transition-all cursor-pointer shadow-md inline-flex items-center gap-2 hover:opacity-90"
                >
                  <Plus className="w-4 h-4" />
                  <span>{getTranslation(language, 'album.createNow')}</span>
                </button>
              </div>
            </div>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4 xl:grid-cols-4 2xl:grid-cols-5 gap-6 sm:gap-7 pt-7 sm:pt-9">
              {albums.map((album) => {
                const albumCleanTracks = deduplicateTracks(album.tracks || []);
                const { primaryCover, layer2Cover, layer3Cover } = getStackedCoverLayers(
                  album,
                  albumCleanTracks
                );
                const albumDownloadedCount = albumCleanTracks.filter(t => isTrackDownloaded(t)).length;
                const isAlbumFullyDownloaded =
                  albumCleanTracks.length > 0 && albumDownloadedCount === albumCleanTracks.length;

                return (
                  <div
                    key={album.id}
                    onClick={() => setSelectedAlbumId(album.id)}
                    className={`relative hover:z-30 p-4 rounded-2xl transition-all duration-300 flex flex-col group cursor-pointer ${
                      isChristmasLight
                        ? 'bg-transparent hover:bg-white/90 hover:shadow-md'
                        : isLight
                        ? 'bg-transparent hover:bg-white/90 hover:shadow-md'
                        : isChristmasDark
                        ? 'bg-transparent hover:bg-[#122b21]/80'
                        : 'bg-transparent hover:bg-white/[0.06]'
                    }`}
                  >
                    {/* Clean Square Cover at rest -> Tilted 3-Layer Obsidian Fan + Rising Vinyl Disc on hover */}
                    <div data-keep-dark="true" className="relative aspect-square w-full shrink-0 mb-4">
                      {/* Layer 3 (Back-most tilted obsidian sleeve) */}
                      <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#181820] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.45)] pointer-events-none z-[1] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.96] transition-all duration-300 ease-out group-hover:opacity-100 group-hover:translate-x-3.5 group-hover:-translate-y-2.5 group-hover:rotate-[4.5deg] group-hover:scale-100">
                        {layer3Cover && (
                          <img
                            src={layer3Cover}
                            alt=""
                            aria-hidden="true"
                            referrerPolicy="no-referrer"
                            className="w-full h-full object-cover object-center opacity-45 brightness-75"
                          />
                        )}
                        <div className="absolute inset-0 bg-gradient-to-b from-black/20 to-black/75" />
                      </div>

                      {/* Layer 2 (Middle tilted obsidian sleeve) */}
                      <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#121219] border border-white/[0.16] shadow-[0_12px_28px_rgba(0,0,0,0.55)] pointer-events-none z-[2] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.98] transition-all duration-300 ease-out group-hover:opacity-100 group-hover:translate-x-2 group-hover:-translate-y-1 group-hover:rotate-[2.2deg] group-hover:scale-100">
                        {layer2Cover && (
                          <img
                            src={layer2Cover}
                            alt=""
                            aria-hidden="true"
                            referrerPolicy="no-referrer"
                            className="w-full h-full object-cover object-center opacity-70 brightness-90"
                          />
                        )}
                        <div className="absolute inset-0 bg-gradient-to-b from-black/10 to-black/65" />
                      </div>

                      {/* Peeking Spinning Glossy Black Vinyl Disc with Cover Art Label */}
                      <div
                        className="absolute top-0 left-1/2 -translate-x-1/2 w-[88%] aspect-square rounded-full pointer-events-none z-[5] opacity-0 translate-y-2 scale-90 transition-all duration-500 ease-out group-hover:opacity-100 group-hover:-translate-y-[36%] group-hover:scale-100 shadow-[0_12px_32px_rgba(0,0,0,0.92)]"
                      >
                        <div
                          className="spytify-vinyl-disc relative w-full h-full rounded-full overflow-hidden flex items-center justify-center"
                          style={{ backgroundColor: '#08080c' }}
                        >
                          {primaryCover && (
                            <img
                              src={primaryCover}
                              alt=""
                              aria-hidden="true"
                              referrerPolicy="no-referrer"
                              className="absolute inset-0 w-full h-full object-cover object-center opacity-[0.2] saturate-125 scale-105"
                            />
                          )}
                          <div
                            className="absolute inset-0 rounded-full pointer-events-none"
                            style={{
                              background:
                                'repeating-radial-gradient(circle at center, rgba(6,6,10,0.92) 0px, rgba(6,6,10,0.92) 1.5px, rgba(34,34,46,0.72) 2.5px, rgba(8,8,12,0.94) 4px)',
                            }}
                          />
                          <div className="absolute inset-[14%] rounded-full border border-white/[0.12] pointer-events-none" />
                          <div
                            className="w-[54%] h-[54%] rounded-full overflow-hidden relative flex items-center justify-center shadow-[0_0_0_2px_rgba(0,0,0,0.88),0_0_0_3px_rgba(255,255,255,0.22)]"
                            style={{
                              background: `radial-gradient(circle at 35% 30%, ${accentColor}, #14141c 88%)`,
                            }}
                          >
                            {primaryCover && (
                              <img
                                src={primaryCover}
                                alt=""
                                aria-hidden="true"
                                referrerPolicy="no-referrer"
                                className="absolute inset-0 w-full h-full object-cover object-center"
                              />
                            )}
                            <span className="absolute inset-[7%] rounded-full border border-white/25 pointer-events-none" />
                            <span
                              className="w-[16%] h-[16%] rounded-full ring-1 ring-white/35 shadow-inner z-10"
                              style={{ backgroundColor: '#09090c' }}
                            />
                          </div>
                        </div>
                        <div
                          className="absolute inset-0 rounded-full pointer-events-none ring-1 ring-white/20"
                          style={{
                            background:
                              'conic-gradient(from 35deg, transparent 0deg, rgba(255,255,255,0.24) 28deg, transparent 62deg, transparent 195deg, rgba(255,255,255,0.14) 225deg, transparent 262deg)',
                          }}
                        />
                      </div>

                      {/* Layer 1 (Front Square Cover) */}
                      <div className="absolute inset-0 z-10 rounded-2xl overflow-hidden bg-[#0e0e0e] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.48)] transition-all duration-300 ease-out group-hover:-translate-x-1 group-hover:translate-y-0.5 group-hover:scale-[1.01] group-hover:shadow-[0_18px_36px_rgba(0,0,0,0.68)]">
                        {primaryCover ? (
                          <img
                            src={primaryCover}
                            alt={album.title}
                            referrerPolicy="no-referrer"
                            onError={(e) => handleImageError(e, album.id)}
                            className="w-full h-full object-cover object-center"
                          />
                        ) : (
                          <div className="w-full h-full flex items-center justify-center text-[#444] bg-zinc-900">
                            <Disc className="w-12 h-12" style={{ color: accentColor }} />
                          </div>
                        )}

                        {/* Tactile LP sleeve overlays fade in on hover */}
                        <div className="absolute inset-y-0 left-0 w-2 bg-gradient-to-r from-white/[0.14] via-black/35 to-transparent pointer-events-none opacity-0 group-hover:opacity-100 transition-opacity duration-300" />
                        <div className="absolute inset-x-0 top-0 h-2 bg-gradient-to-b from-black/45 to-transparent pointer-events-none opacity-0 group-hover:opacity-100 transition-opacity duration-300" />
                        <div className="absolute inset-0 bg-gradient-to-tr from-black/25 via-transparent to-white/[0.08] pointer-events-none opacity-0 group-hover:opacity-100 transition-opacity duration-300" />

                        {/* Top-right Delete Album Button (opens confirmation pop-up) */}
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            setAlbumToDelete(album);
                          }}
                          className="absolute top-2.5 right-2.5 w-8 h-8 rounded-full bg-black/75 hover:bg-red-500 text-slate-300 hover:text-white border border-white/10 hover:border-red-400 flex items-center justify-center shadow-lg opacity-0 group-hover:opacity-100 transition-all cursor-pointer z-10"
                          title={language === 'vi' ? 'Xóa album này' : 'Delete this album'}
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>

                        <div 
                          onClick={(e) => {
                            e.stopPropagation();
                            if (albumCleanTracks.length > 0) {
                              onPlayAlbum({ ...album, tracks: albumCleanTracks });
                            } else {
                              setSelectedAlbumId(album.id);
                            }
                          }}
                          className="absolute right-2.5 bottom-2.5 w-10 h-10 rounded-full flex items-center justify-center shadow-lg opacity-100 sm:opacity-0 sm:translate-y-2 sm:group-hover:opacity-100 sm:group-hover:translate-y-0 transition-all cursor-pointer z-10"
                          style={{
                            backgroundColor: accentColor,
                            color: getContrastTextColor(accentColor),
                          }}
                        >
                          <Play className="w-4 h-4 fill-current ml-0.5" />
                        </div>

                        {downloadingAlbumId === album.id ? (
                          <div
                            onClick={(e) => {
                              e.stopPropagation();
                              onCancelDownloadAlbum?.(album.id);
                            }}
                            className="absolute left-2.5 bottom-2.5 w-8 h-8 rounded-full bg-rose-600 hover:bg-rose-500 text-white border border-rose-400 flex items-center justify-center shadow-lg transition-all cursor-pointer animate-pulse z-10"
                            title={language === 'vi' ? 'Dừng tải album này' : 'Stop downloading this album'}
                          >
                            <Square className="w-3.5 h-3.5 fill-current" />
                          </div>
                        ) : (
                          !isAlbumFullyDownloaded &&
                          onDownloadAlbum &&
                          albumCleanTracks.some(t => !isTrackDownloaded(t)) && (
                            <div
                              onClick={(e) => {
                                e.stopPropagation();
                                onDownloadAlbum({ ...album, tracks: albumCleanTracks });
                              }}
                              className="absolute left-2.5 bottom-2.5 w-8 h-8 rounded-full bg-[#101018]/90 hover:bg-[#1a1a24] text-white border border-[#2a2a38] flex items-center justify-center shadow-lg opacity-100 sm:opacity-0 sm:translate-y-2 sm:group-hover:opacity-100 sm:group-hover:translate-y-0 transition-all cursor-pointer z-10"
                              title={language === 'vi' ? 'Tải xuống album này' : 'Download this album'}
                            >
                              <Download className="w-3.5 h-3.5" style={{ color: accentColor }} />
                            </div>
                          )
                        )}
                      </div>
                    </div>

                    <p className={`text-sm font-bold truncate transition-colors ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {album.title}
                    </p>
                    <div className="flex items-center justify-between gap-1 mt-0.5">
                      <p className={`text-xs font-mono truncate ${isLight ? 'text-slate-500' : 'text-[#777]'}`}>
                        {getTranslation(language, 'album.trackCount', { count: albumCleanTracks.length })}
                      </p>
                      {isAlbumFullyDownloaded ? (
                        <span
                          className={`w-4 h-4 rounded-full inline-flex items-center justify-center shrink-0 ${
                            isLight ? 'bg-emerald-600 text-white' : 'bg-emerald-500 text-black'
                          }`}
                          title={language === 'vi' ? 'Đã tải xuống toàn bộ album' : 'Album downloaded'}
                        >
                          <Check className="w-2.5 h-2.5 stroke-[3]" />
                        </span>
                      ) : albumDownloadedCount > 0 ? (
                        <span
                          className={`inline-flex items-center gap-1 text-[10px] font-mono font-semibold shrink-0 tabular-nums ${
                            isLight ? 'text-emerald-700' : 'text-emerald-400'
                          }`}
                          title={
                            language === 'vi'
                              ? `Đã tải ${albumDownloadedCount}/${albumCleanTracks.length} bài hát`
                              : `Downloaded ${albumDownloadedCount}/${albumCleanTracks.length}`
                          }
                        >
                          <CheckCircle2 className="w-3 h-3 shrink-0" />
                          <span>{albumDownloadedCount}/{albumCleanTracks.length}</span>
                        </span>
                      ) : null}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      )}
    </div>
  );
};
