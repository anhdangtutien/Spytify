import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { convertFileSrc, invoke } from '@tauri-apps/api/core';
import { open } from '@tauri-apps/plugin-dialog';
import { sanitizeExternalUrl } from '../utils/safeExternalUrl';
import {
  BadgeCheck,
  Check,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock3,
  Disc3,
  Film,
  Image as ImageIcon,
  Loader2,
  MessageSquare,
  Music,
  ArrowLeft,
  Pause,
  Pencil,
  Play,
  Shuffle,
  FolderPlus,
  Plus,
  Search,
  Send,
  ShieldCheck,
  Trash2,
  Upload,
  UserRound,
  X,
} from 'lucide-react';
import {
  CatalogAlbum,
  CatalogArtist,
  CatalogTrack,
  catalogTrackToTrack,
  completeCatalogTrack,
  completeCatalogVideo,
  createCatalogTrack,
  createCatalogUploadTicket,
  createCatalogVideoUploadTicket,
  deleteArtistProfile,
  deleteCatalogAlbum,
  deleteCatalogTrack,
  fetchCatalogDetailed,
  getCatalogStreamUrl,
  getCatalogVideoUrl,
  resolveTrackArtwork,
  reviewArtistProfile,
  reviewCatalogTrack,
  submitArtistProfile,
  updateCatalogTrack,
  uploadCatalogAudio,
} from '../services/catalog';
import { LanguageCode, pickLang } from '../locales/i18n';
import { Track, User } from '../types';
import { submitSupportTicket } from '../services/supabase';
import { CURRENT_VERSION } from '../services/updater';
import { SpytifyArtistIcon, SpytifyBrandLogo, SpyJamIcon } from './Icons';
import { SpyJamLoadingScreen } from './SplashScreen';
import { uploadImageToR2 } from '../services/r2Storage';
import { compressProfileImageDataUrl, normalizeProfileImage } from '../utils/profileImage';
import { applyCoverAutoZoom, getContrastTextColor, handleImageError, optimizeThumbnailUrl } from '../utils/trackUtils';

interface MusicCatalogViewProps {
  language: LanguageCode;
  accentColor: string;
  themeMode: 'dark' | 'light';
  seasonalTheme?: 'none' | 'christmas';
  liquidGlass?: boolean;
  currentTrack?: Track | null;
  isPlaying?: boolean;
  onTogglePlay?: () => void;
  isAdmin: boolean;
  currentUser?: User | null;
  onPlayTrack: (track: Track) => void;
  showNotification: (message: string) => void;
  onApiAuthRequired?: () => void;
  initialArtistFilter?: string | null;
  onConsumeInitialArtistFilter?: () => void;
}

interface UploadFormState {
  title: string;
  artist: string;
  album: string;
  coverUrl: string;
  description: string;
  trackNo: string;
  file: File | null;
  durationSecs: number;
}

const EMPTY_FORM: UploadFormState = {
  title: '',
  artist: '',
  album: '',
  coverUrl: '',
  description: '',
  trackNo: '1',
  file: null,
  durationSecs: 0,
};

// Module-level cache so the Spytify Artist view keeps its data/filter/opened
// album when the user switches views and comes back (no refetch flash).
const catalogViewMemo: {
  albums: CatalogAlbum[];
  tracks: CatalogTrack[];
  artists: CatalogArtist[];
  myArtist: CatalogArtist | null;
  artistSubmissions: CatalogArtist[];
  artistFilter: string | null;
  selectedAlbumId: string | null;
} = {
  albums: [],
  tracks: [],
  artists: [],
  myArtist: null,
  artistSubmissions: [],
  artistFilter: null,
  selectedAlbumId: null,
};

interface PendingCatalogTrack {
  id: string;
  title: string;
  artist: string;
  file: File | null;
  videoFile: File | null;
  durationSecs: number;
  coverUrl: string | null;
  coverManuallySet?: boolean;
}

function createBlankPendingTrack(): PendingCatalogTrack {
  return {
    id:
      typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
        ? crypto.randomUUID()
        : `pending_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
    title: '',
    artist: '',
    file: null,
    videoFile: null,
    durationSecs: 0,
    coverUrl: null,
    coverManuallySet: false,
  };
}

interface ArtistFormState {
  stageName: string;
  bio: string;
  avatarUrl: string;
}

const EMPTY_ARTIST_FORM: ArtistFormState = {
  stageName: '',
  bio: '',
  avatarUrl: '',
};

type ReviewPromptState =
  | {
      kind: 'artist';
      artist: CatalogArtist;
      decision: 'rejected' | 'changes_requested';
      closeSelectedArtistAfter?: boolean;
    }
  | {
      kind: 'track';
      track: CatalogTrack;
      decision: 'rejected' | 'changes_requested';
    };

interface ConfirmActionState {
  title: string;
  message: string;
  confirmLabel: string;
  onConfirm: () => Promise<void>;
}

function artistStatusLabel(status: string | undefined, language: LanguageCode): string {
  switch (status) {
    case 'approved':
      return pickLang(language, { vi: 'Đã duyệt', en: 'Approved', ja: '承認済み', zh: '已通过', ko: '승인됨' });
    case 'rejected':
      return pickLang(language, { vi: 'Bị từ chối', en: 'Rejected', ja: '却下', zh: '已拒绝', ko: '거절됨' });
    case 'changes_requested':
      return pickLang(language, { vi: 'Cần chỉnh sửa', en: 'Changes requested', ja: '修正が必要', zh: '需要修改', ko: '수정 필요' });
    case 'published':
      return pickLang(language, { vi: 'Đã phát hành', en: 'Published', ja: '公開済み', zh: '已发布', ko: '게시됨' });
    case 'uploading':
      return pickLang(language, { vi: 'Đang tải lên', en: 'Uploading', ja: 'アップロード中', zh: '上传中', ko: '업로드 중' });
    default:
      return pickLang(language, { vi: 'Chờ duyệt', en: 'Pending', ja: '承認待ち', zh: '待审核', ko: '대기 중' });
  }
}

function readAudioDuration(file: File, nativePath?: string | null): Promise<number> {
  // Native builds can probe the file header directly in Rust (symphonia) —
  // no HTMLAudioElement decode, no blob URL. Falls back to the <audio> path
  // for the web build or when the file has no usable path.
  if (nativePath) {
    return invoke<number>('probe_audio_duration', { path: nativePath })
      .then(secs => (Number.isFinite(secs) && secs > 0 ? Math.round(secs) : 0))
      .catch(() => readAudioDurationFromElement(file));
  }
  return readAudioDurationFromElement(file);
}

function readAudioDurationFromElement(file: File): Promise<number> {
  return new Promise(resolve => {
    const url = URL.createObjectURL(file);
    const audio = document.createElement('audio');
    const done = (value: number) => {
      URL.revokeObjectURL(url);
      audio.remove();
      resolve(value);
    };
    audio.preload = 'metadata';
    audio.onloadedmetadata = () => done(Number.isFinite(audio.duration) ? Math.round(audio.duration) : 0);
    audio.onerror = () => done(0);
    audio.src = url;
  });
}

export const MusicCatalogView: React.FC<MusicCatalogViewProps> = ({
  language,
  accentColor,
  themeMode,
  seasonalTheme = 'none',
  liquidGlass = false,
  currentTrack = null,
  isPlaying = false,
  onTogglePlay,
  isAdmin,
  currentUser,
  onPlayTrack,
  showNotification,
  onApiAuthRequired,
  initialArtistFilter,
  onConsumeInitialArtistFilter,
}) => {
  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';
  const isChristmasDark = isChristmas && !isLight;
  const isChristmasLight = isChristmas && isLight;
  const [isDetailCoverHovered, setIsDetailCoverHovered] = useState(false);
  const isDesktopTauri =
    typeof window !== 'undefined' &&
    Boolean((window as any).__TAURI_INTERNALS__) &&
    !Boolean((window as any).__TAURI_WEB_SHIM__);
  const [albums, setAlbums] = useState<CatalogAlbum[]>(() => catalogViewMemo.albums);
  const [tracks, setTracks] = useState<CatalogTrack[]>(() => catalogViewMemo.tracks);
  const [myArtist, setMyArtist] = useState<CatalogArtist | null>(() => catalogViewMemo.myArtist);
  const [artistSubmissions, setArtistSubmissions] = useState<CatalogArtist[]>(() => catalogViewMemo.artistSubmissions);
  const [artists, setArtists] = useState<CatalogArtist[]>(() => catalogViewMemo.artists);
  const [artistFilter, setArtistFilter] = useState<string | null>(() => catalogViewMemo.artistFilter);
  const [selectedArtist, setSelectedArtist] = useState<CatalogArtist | null>(null);
  const [selectedAlbumId, setSelectedAlbumId] = useState<string | null>(() => catalogViewMemo.selectedAlbumId);
  const [expandedArtistAlbumId, setExpandedArtistAlbumId] = useState<string | null>(null);
  const [loading, setLoading] = useState(() => catalogViewMemo.albums.length === 0 && catalogViewMemo.tracks.length === 0);
  // Persist the current catalog view state into the module-level memo.
  useEffect(() => {
    catalogViewMemo.albums = albums;
    catalogViewMemo.tracks = tracks;
    catalogViewMemo.artists = artists;
    catalogViewMemo.myArtist = myArtist;
    catalogViewMemo.artistSubmissions = artistSubmissions;
    catalogViewMemo.artistFilter = artistFilter;
    catalogViewMemo.selectedAlbumId = selectedAlbumId;
  }, [albums, tracks, artists, myArtist, artistSubmissions, artistFilter, selectedAlbumId]);
  const [catalogAuthError, setCatalogAuthError] = useState(false);
  const [query, setQuery] = useState('');
  const [albumQuery, setAlbumQuery] = useState('');

  useEffect(() => {
    if (!initialArtistFilter) return;
    setArtistFilter(initialArtistFilter);
    setSelectedAlbumId(null);
    onConsumeInitialArtistFilter?.();
  }, [initialArtistFilter, onConsumeInitialArtistFilter]);

  useEffect(() => {
    setAlbumQuery('');
  }, [selectedAlbumId]);
  const [uploadOpen, setUploadOpen] = useState(false);
  const [busyTrackId, setBusyTrackId] = useState<string | null>(null);
  const [form, setForm] = useState<UploadFormState>(EMPTY_FORM);
  const [uploading, setUploading] = useState(false);
  const [artworkLoading, setArtworkLoading] = useState(false);
  const [coverUploading, setCoverUploading] = useState(false);
  const [optimizingFile, setOptimizingFile] = useState(false);
  const [pendingTracks, setPendingTracks] = useState<PendingCatalogTrack[]>(() => [createBlankPendingTrack()]);
  const [pendingCoverUploadingId, setPendingCoverUploadingId] = useState<string | null>(null);
  const [artistFormOpen, setArtistFormOpen] = useState(false);
  const [artistForm, setArtistForm] = useState<ArtistFormState>(EMPTY_ARTIST_FORM);
  const [artistSaving, setArtistSaving] = useState(false);
  const [artistAvatarUploading, setArtistAvatarUploading] = useState(false);
  const [reviewBusyId, setReviewBusyId] = useState<string | null>(null);
  const [reviewPrompt, setReviewPrompt] = useState<ReviewPromptState | null>(null);
  const [reviewNoteInput, setReviewNoteInput] = useState('');
  const [confirmAction, setConfirmAction] = useState<ConfirmActionState | null>(null);
  const [confirmBusy, setConfirmBusy] = useState(false);
  const [editingTrack, setEditingTrack] = useState<CatalogTrack | null>(null);
  const [editForm, setEditForm] = useState({ title: '', artist: '', album: '', trackNo: '1', coverUrl: '' });
  const [editCoverUploading, setEditCoverUploading] = useState(false);
  const [ticketOpen, setTicketOpen] = useState(false);
  const [ticketTitle, setTicketTitle] = useState('');
  const [ticketDescription, setTicketDescription] = useState('');
  const [ticketSending, setTicketSending] = useState(false);

  const loadCatalog = useCallback(async (force = false) => {
    if (catalogViewMemo.albums.length === 0 && catalogViewMemo.tracks.length === 0) {
      setLoading(true);
    }
    try {
      const result = await fetchCatalogDetailed(isAdmin, { force });
      if (!result.data) {
        setCatalogAuthError(result.status === 401);
        const detail = result.status === 401
          ? pickLang(language, {
              vi: 'Phiên API hết hạn. Đăng xuất rồi đăng nhập lại.',
              en: 'API session expired. Sign out and sign in again.',
              ja: 'APIセッションが切れました。ログアウトして再ログインしてください。',
              zh: 'API 会话已过期，请退出后重新登录。',
              ko: 'API ì„¸ì…˜ì´ ë§Œë£Œë˜ì—ˆìŠµë‹ˆë‹¤. ë¡œê·¸ì•„ì›ƒ í›„ ë‹¤ì‹œ ë¡œê·¸ì¸í•˜ì„¸ìš”.',
            })
          : `HTTP ${result.status || 'network'}${result.error ? ` · ${result.error}` : ''}`;
        showNotification(
          `${pickLang(language, {
            vi: 'Không tải được kho nhạc.',
            en: 'Could not load the music library.',
            ja: '音楽ライブラリを読み込めません。',
            zh: '无法加载音乐库。',
            ko: 'ìŒì•… ë¼ì´ë¸ŒëŸ¬ë¦¬ë¥¼ ë¶ˆëŸ¬ì˜¬ ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
          })} ${detail}`
        );
        return;
      }
      setCatalogAuthError(false);
      const data = result.data;
      setAlbums(data.albums);
      setTracks(data.tracks);
      setMyArtist(data.myArtist);
      setArtistSubmissions(data.artistSubmissions);
      setArtists(data.artists);
    } finally {
      setLoading(false);
    }
  }, [isAdmin, language, showNotification, currentUser?.id]);

  useEffect(() => {
    void loadCatalog(false);
  }, [loadCatalog]);

  useEffect(() => {
    const handleSessionUpdated = () => {
      void loadCatalog(true);
    };
    window.addEventListener('spytify:api-session-updated', handleSessionUpdated);
    return () => window.removeEventListener('spytify:api-session-updated', handleSessionUpdated);
  }, [loadCatalog]);

  const canUpload = isAdmin || myArtist?.status === 'approved';
  const readyTrackCount = pendingTracks.filter(track => track.file && track.title.trim()).length;
  const isTrackOwner = useCallback(
    (track: CatalogTrack) => Boolean(myArtist && track.created_by === myArtist.user_id),
    [myArtist]
  );

  const trackBelongsToArtist = useCallback(
    (track: CatalogTrack, artist: CatalogArtist) =>
      track.artist_id === artist.id ||
      track.created_by === artist.user_id ||
      track.artist.trim().toLowerCase() === artist.stage_name.trim().toLowerCase(),
    []
  );

  const trackBelongsToAlbum = useCallback((track: CatalogTrack, album: CatalogAlbum) => {
    if (track.album_id) {
      return track.album_id === album.id;
    }
    return (
      track.album.trim().toLowerCase() === album.title.trim().toLowerCase() &&
      track.artist.trim().toLowerCase() === album.artist.trim().toLowerCase()
    );
  }, []);

  const albumBelongsToArtist = useCallback(
    (album: CatalogAlbum, artist: CatalogArtist) =>
      album.artist_id === artist.id ||
      album.artist.trim().toLowerCase() === artist.stage_name.trim().toLowerCase() ||
      tracks.some(track => track.album_id === album.id && trackBelongsToArtist(track, artist)),
    [tracks, trackBelongsToArtist]
  );

  const pendingArtistSubmissions = useMemo(
    () => artistSubmissions.filter(artist => artist.status === 'pending'),
    [artistSubmissions]
  );

  const activeBrowseArtist = useMemo(
    () =>
      artistFilter
        ? artists.find(artist => artist.id === artistFilter || artist.stage_name === artistFilter) || null
        : null,
    [artistFilter, artists]
  );

  // Native (Rust) catalog filtering: typing stays responsive on large catalogs.
  const [nativeCatalog, setNativeCatalog] = useState<{
    artists: CatalogArtist[];
    albums: CatalogAlbum[];
    tracks: CatalogTrack[];
    selectedArtistAlbums: CatalogAlbum[];
    selectedArtistTracks: CatalogTrack[];
    orphanArtistTracks: CatalogTrack[];
    selectedAlbumTracks: CatalogTrack[];
  } | null>(null);

  const jsFilteredArtists = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return artists;
    return artists.filter(artist => {
      if (`${artist.stage_name} ${artist.bio}`.toLowerCase().includes(q)) {
        return true;
      }
      const hasMatchingAlbum = albums.some(
        album =>
          albumBelongsToArtist(album, artist) &&
          `${album.title} ${album.artist}`.toLowerCase().includes(q)
      );
      if (hasMatchingAlbum) return true;
      return tracks.some(
        track =>
          trackBelongsToArtist(track, artist) &&
          `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(q)
      );
    });
  }, [query, artists, albums, tracks, albumBelongsToArtist, trackBelongsToArtist]);

  const filteredArtists = nativeCatalog?.artists ?? jsFilteredArtists;

  const jsFilteredAlbums = useMemo(() => {
    const q = query.trim().toLowerCase();
    return albums.filter(album => {
      // The catalog album shelf lists albums released by Spytify artists only.
      if (!artists.some(artist => albumBelongsToArtist(album, artist))) {
        return false;
      }
      if (activeBrowseArtist && !albumBelongsToArtist(album, activeBrowseArtist)) {
        return false;
      }
      if (!q) return true;
      if (`${album.title} ${album.artist}`.toLowerCase().includes(q)) {
        return true;
      }
      return tracks.some(
        track =>
          trackBelongsToAlbum(track, album) &&
          `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(q)
      );
    });
  }, [albums, activeBrowseArtist, albumBelongsToArtist, query, tracks, trackBelongsToAlbum]);

  const filteredAlbums = nativeCatalog?.albums ?? jsFilteredAlbums;

  const selectedAlbum = useMemo(
    () =>
      selectedAlbumId && selectedAlbumId !== '__singles__'
        ? filteredAlbums.find(album => album.id === selectedAlbumId) || null
        : null,
    [filteredAlbums, selectedAlbumId]
  );

  useEffect(() => {
    const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
    if (!canInvoke) {
      setNativeCatalog(null);
      return;
    }
    let cancelled = false;
    const activeArtistPayload = activeBrowseArtist
      ? { id: activeBrowseArtist.id, user_id: activeBrowseArtist.user_id, stage_name: activeBrowseArtist.stage_name }
      : null;
    const selectedArtistPayload = selectedArtist
      ? { id: selectedArtist.id, user_id: selectedArtist.user_id, stage_name: selectedArtist.stage_name }
      : null;
    const selectedAlbumPayload = selectedAlbum ? { ...selectedAlbum } : null;
    const timer = window.setTimeout(() => {
      invoke<{
        artists: CatalogArtist[];
        albums: CatalogAlbum[];
        tracks: CatalogTrack[];
        selectedArtistAlbums: CatalogAlbum[];
        selectedArtistTracks: CatalogTrack[];
        orphanArtistTracks: CatalogTrack[];
        selectedAlbumTracks: CatalogTrack[];
      }>('filter_catalog', {
        artists,
        albums,
        tracks,
        query,
        activeArtist: activeArtistPayload,
        selectedArtist: selectedArtistPayload,
        selectedAlbum: selectedAlbumPayload,
      })
        .then(result => {
          if (!cancelled && result) setNativeCatalog(result);
        })
        .catch(() => {
          if (!cancelled) setNativeCatalog(null);
        });
    }, 120);
    return () => {
      window.clearTimeout(timer);
      cancelled = true;
    };
  }, [query, artists, albums, tracks, activeBrowseArtist, selectedArtist, selectedAlbum]);


  const jsSelectedAlbumTracks = useMemo(() => {
    if (!selectedAlbum) return [];
    return tracks
      .filter(track => trackBelongsToAlbum(track, selectedAlbum))
      .sort((a, b) => (a.track_no || 0) - (b.track_no || 0));
  }, [selectedAlbum, tracks, trackBelongsToAlbum]);

  const selectedAlbumTracks = nativeCatalog?.selectedAlbumTracks ?? jsSelectedAlbumTracks;

  const jsOrphanArtistTracks = useMemo(() => {
    if (!activeBrowseArtist) return [];
    return tracks
      .filter(
        track =>
          trackBelongsToArtist(track, activeBrowseArtist) &&
          !filteredAlbums.some(album => trackBelongsToAlbum(track, album))
      )
      .sort((a, b) => (a.track_no || 0) - (b.track_no || 0));
  }, [activeBrowseArtist, tracks, trackBelongsToArtist, filteredAlbums, trackBelongsToAlbum]);

  const orphanArtistTracks = nativeCatalog?.orphanArtistTracks ?? jsOrphanArtistTracks;

  const jsFilteredTracks = useMemo(() => {
    const q = query.trim().toLowerCase();
    return tracks.filter(track => {
      if (activeBrowseArtist && !trackBelongsToArtist(track, activeBrowseArtist)) {
        return false;
      }
      if (!q) return true;
      return `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(q);
    });
  }, [query, tracks, activeBrowseArtist, trackBelongsToArtist]);

  const filteredTracks = nativeCatalog?.tracks ?? jsFilteredTracks;

  // Mouse wheel scrolls the catalog carousels horizontally (artists & albums).
  useEffect(() => {
    const handleWheel = (event: WheelEvent) => {
      if (event.ctrlKey) return;
      const target = event.target as HTMLElement | null;
      const row = target?.closest?.('.catalog-x-scroll') as HTMLElement | null;
      if (!row || row.scrollWidth <= row.clientWidth) return;
      const delta = Math.abs(event.deltaY) > Math.abs(event.deltaX) ? event.deltaY : event.deltaX;
      if (!delta) return;
      event.preventDefault();
      row.scrollLeft += delta;
    };
    window.addEventListener('wheel', handleWheel, { passive: false });
    return () => window.removeEventListener('wheel', handleWheel);
  }, []);
  const jsSelectedArtistAlbums = useMemo(() => {
    if (!selectedArtist) return [];
    const name = selectedArtist.stage_name.trim().toLowerCase();
    return albums.filter(
      album =>
        album.artist_id === selectedArtist.id ||
        album.artist.trim().toLowerCase() === name
    );
  }, [albums, selectedArtist]);

  const selectedArtistAlbums = nativeCatalog?.selectedArtistAlbums ?? jsSelectedArtistAlbums;

  const jsSelectedArtistTracks = useMemo(() => {
    if (!selectedArtist) return [];
    const name = selectedArtist.stage_name.trim().toLowerCase();
    return tracks.filter(
      track =>
        track.artist_id === selectedArtist.id ||
        track.created_by === selectedArtist.user_id ||
        track.artist.trim().toLowerCase() === name
    );
  }, [tracks, selectedArtist]);

  const selectedArtistTracks = nativeCatalog?.selectedArtistTracks ?? jsSelectedArtistTracks;

  const selectedAlbumTotalSecs = useMemo(
    () => selectedAlbumTracks.reduce((sum, track) => sum + (Number(track.duration_secs) || 0), 0),
    [selectedAlbumTracks]
  );
  const selectedAlbumPublishedCount = useMemo(
    () => selectedAlbumTracks.filter(track => track.status === 'published').length,
    [selectedAlbumTracks]
  );
  const albumById = useMemo(() => {
    const map = new Map<string, CatalogAlbum>();
    albums.forEach(album => map.set(album.id, album));
    return map;
  }, [albums]);

  const handlePlay = async (track: CatalogTrack) => {
    if (busyTrackId) return;
    setBusyTrackId(track.id);
    try {
      const url = await getCatalogStreamUrl(track.id);
      if (!url) {
        showNotification(
          pickLang(language, {
            vi: 'Bài hát chưa sẵn sàng hoặc không tạo được link phát.',
            en: 'This track is not ready or a stream URL could not be created.',
            ja: 'この曲は再生準備ができていないか、URLを作成できません。',
            zh: '歌曲未就绪或无法创建播放链接。',
            ko: 'ê³¡ì´ ì¤€ë¹„ë˜ì§€ ì•Šì•˜ê±°ë‚˜ ìž¬ìƒ URLì„ ë§Œë“¤ ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
          })
        );
        return;
      }
      const videoUrl = track.has_video ? await getCatalogVideoUrl(track.id) : null;
      const albumCover = track.album_id ? albumById.get(track.album_id)?.cover_url || null : null;
      onPlayTrack(catalogTrackToTrack(track, url, videoUrl, albumCover) as Track);
    } finally {
      setBusyTrackId(null);
    }
  };

  const handleDeleteTrack = (track: CatalogTrack) => {
    if ((!isAdmin && !isTrackOwner(track)) || busyTrackId) return;
    setConfirmAction({
      title: pickLang(language, {
        vi: 'Xóa bài hát',
        en: 'Delete track',
        ja: '曲を削除',
        zh: '删除歌曲',
        ko: 'ê³¡ ì‚­ì œ',
      }),
      message: pickLang(language, {
        vi: `Xóa "${track.title}" khỏi kho nhạc?`,
        en: `Delete "${track.title}" from the library?`,
        ja: `「${track.title}」をライブラリから削除しますか？`,
        zh: `从音乐库删除“${track.title}”？`,
        ko: `"${track.title}"ì„(ë¥¼) ë¼ì´ë¸ŒëŸ¬ë¦¬ì—ì„œ ì‚­ì œí• ê¹Œìš”?`,
      }),
      confirmLabel: pickLang(language, { vi: 'Xóa bài', en: 'Delete', ja: '削除', zh: '删除', ko: '삭제' }),
      onConfirm: async () => {
        setBusyTrackId(track.id);
        try {
          if (await deleteCatalogTrack(track.id)) {
            setTracks(prev => prev.filter(item => item.id !== track.id));
            showNotification(
              pickLang(language, { vi: 'Đã xóa bài hát.', en: 'Track deleted.', ja: '曲を削除しました。', zh: '歌曲已删除。', ko: '곡을 삭제했습니다.' })
            );
          }
        } finally {
          setBusyTrackId(null);
        }
      },
    });
  };

  const handleDeleteAlbum = (album: CatalogAlbum) => {
    if (!isAdmin) return;
    setConfirmAction({
      title: pickLang(language, {
        vi: 'Xóa album',
        en: 'Delete album',
        ja: 'アルバムを削除',
        zh: '删除专辑',
        ko: 'ì•¨ë²” ì‚­ì œ',
      }),
      message: pickLang(language, {
        vi: `Xóa album "${album.title}" và toàn bộ bài hát?`,
        en: `Delete album "${album.title}" and all its tracks?`,
        ja: `アルバム「${album.title}」と全曲を削除しますか？`,
        zh: `删除专辑“${album.title}”及全部歌曲？`,
        ko: `ì•¨ë²” "${album.title}"ê³¼(ì™€) ëª¨ë“  ê³¡ì„ ì‚­ì œí• ê¹Œìš”?`,
      }),
      confirmLabel: pickLang(language, { vi: 'Xóa album', en: 'Delete', ja: '削除', zh: '删除', ko: '삭제' }),
      onConfirm: async () => {
        if (await deleteCatalogAlbum(album.id)) {
          if (selectedAlbumId === album.id) {
            setSelectedAlbumId(null);
          }
          await loadCatalog();
          showNotification(
            pickLang(language, { vi: 'Đã xóa album.', en: 'Album deleted.', ja: 'アルバムを削除しました。', zh: '专辑已删除。', ko: '앨범을 삭제했습니다.' })
          );
        }
      },
    });
  };

  const openUpload = () => {
    setForm({
      ...EMPTY_FORM,
      artist: isAdmin ? '' : myArtist?.stage_name || '',
    });
    setPendingTracks([createBlankPendingTrack()]);
    setUploadOpen(true);
  };

  const openArtistForm = () => {
    setArtistForm({
      stageName: myArtist?.stage_name || '',
      bio: myArtist?.bio || '',
      avatarUrl: myArtist?.avatar_url || '',
    });
    setArtistFormOpen(true);
  };

  const handleArtistAvatarFile = async (file: File | null) => {
    if (!file || !file.type.startsWith('image/') || artistAvatarUploading) return;
    setArtistAvatarUploading(true);
    try {
      const compressed = await normalizeProfileImage(file, 'avatar');
      const url = await uploadImageToR2(
        'artists',
        myArtist?.id || currentUser?.id || 'artist',
        compressed
      );
      setArtistForm(prev => ({ ...prev, avatarUrl: url || compressed }));
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không tải được ảnh đại diện. Kiểm tra R2 hoặc chọn ảnh nhỏ hơn.',
          en: 'Could not upload the avatar. Check R2 or choose a smaller image.',
          ja: 'アバターをアップロードできませんでした。R2または画像サイズを確認してください。',
          zh: '无法上传头像。请检查 R2 或选择更小的图片。',
          ko: 'ì•„ë°”íƒ€ë¥¼ ì—…ë¡œë“œí•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤. R2 ë˜ëŠ” ë” ìž‘ì€ ì´ë¯¸ì§€ë¥¼ í™•ì¸í•˜ì„¸ìš”.',
        })
      );
    } finally {
      setArtistAvatarUploading(false);
    }
  };

  const handleSubmitArtist = async (e: React.FormEvent) => {
    e.preventDefault();
    if (artistSaving || !artistForm.stageName.trim()) return;
    setArtistSaving(true);
    try {
      const saved = await submitArtistProfile({
        stageName: artistForm.stageName.trim(),
        bio: artistForm.bio.trim(),
        avatarUrl: artistForm.avatarUrl.trim() || null,
      });
      if (!saved) throw new Error('artist');
      setMyArtist(saved);
      setArtistFormOpen(false);
      await loadCatalog();
      showNotification(
        pickLang(language, {
          vi: 'Đã gửi hồ sơ artist. Vui lòng chờ admin kiểm duyệt.',
          en: 'Artist profile submitted. Please wait for admin review.',
          ja: 'アーティストプロフィールを送信しました。管理者の承認をお待ちください。',
          zh: '艺术家资料已提交，请等待管理员审核。',
          ko: 'ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ì„ ì œì¶œí–ˆìŠµë‹ˆë‹¤. ê´€ë¦¬ìž ìŠ¹ì¸ì„ ê¸°ë‹¤ë ¤ ì£¼ì„¸ìš”.',
        })
      );
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Gửi hồ sơ artist thất bại. Kiểm tra đăng nhập và chạy lại supabase_catalog.sql.',
          en: 'Could not submit artist profile. Check login and run supabase_catalog.sql again.',
          ja: 'アーティストプロフィールを送信できませんでした。ログインとSQLを確認してください。',
          zh: '提交艺术家资料失败。请检查登录并重新运行 SQL。',
          ko: 'ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ ì œì¶œì— ì‹¤íŒ¨í–ˆìŠµë‹ˆë‹¤. ë¡œê·¸ì¸ê³¼ SQLì„ í™•ì¸í•˜ì„¸ìš”.',
        })
      );
    } finally {
      setArtistSaving(false);
    }
  };

  const submitArtistReview = async (
    artist: CatalogArtist,
    decision: 'approved' | 'rejected' | 'changes_requested',
    note: string,
    closeSelectedArtistAfter?: boolean
  ) => {
    setReviewBusyId(artist.id);
    try {
      if (await reviewArtistProfile(artist.id, decision, note)) {
        await loadCatalog();
        if (closeSelectedArtistAfter) {
          setSelectedArtist(null);
        }
        showNotification(
          pickLang(language, {
            vi: 'Đã cập nhật hồ sơ artist.',
            en: 'Artist profile updated.',
            ja: 'アーティストプロフィールを更新しました。',
            zh: '艺术家资料已更新。',
            ko: 'ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ì„ ì—…ë°ì´íŠ¸í–ˆìŠµë‹ˆë‹¤.',
          })
        );
        return true;
      }
      return false;
    } finally {
      setReviewBusyId(null);
    }
  };

  const handleReviewArtist = async (
    artist: CatalogArtist,
    decision: 'approved' | 'rejected' | 'changes_requested',
    opts?: { closeSelectedArtistAfter?: boolean }
  ) => {
    if (!isAdmin || reviewBusyId) return;
    if (decision !== 'approved') {
      setReviewNoteInput(artist.review_note || '');
      setReviewPrompt({
        kind: 'artist',
        artist,
        decision,
        closeSelectedArtistAfter: opts?.closeSelectedArtistAfter,
      });
      return;
    }
    await submitArtistReview(artist, decision, '', opts?.closeSelectedArtistAfter);
  };

  const handleDeleteArtist = (
    artist: CatalogArtist,
    opts?: { closeSelectedArtistAfter?: boolean }
  ) => {
    if (!isAdmin || reviewBusyId) return;
    setConfirmAction({
      title: pickLang(language, {
        vi: 'Xóa hồ sơ artist',
        en: 'Delete artist profile',
        ja: 'アーティストを削除',
        zh: '删除艺术家资料',
        ko: 'ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ ì‚­ì œ',
      }),
      message: pickLang(language, {
        vi: `Xóa hồ sơ artist "${artist.stage_name}"? Artist này sẽ mất quyền đăng nhạc.`,
        en: `Delete artist profile "${artist.stage_name}"? This artist will lose upload access.`,
        ja: `アーティスト「${artist.stage_name}」を削除しますか？アップロード権限が失われます。`,
        zh: `删除艺术家“${artist.stage_name}”？该艺术家将失去上传权限。`,
        ko: `"${artist.stage_name}" ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ì„ ì‚­ì œí• ê¹Œìš”? ì—…ë¡œë“œ ê¶Œí•œì´ ì‚¬ë¼ì§‘ë‹ˆë‹¤.`,
      }),
      confirmLabel: pickLang(language, { vi: 'Xóa hồ sơ', en: 'Delete', ja: '削除', zh: '删除', ko: '삭제' }),
      onConfirm: async () => {
        setReviewBusyId(artist.id);
        try {
          if (await deleteArtistProfile(artist.id)) {
            await loadCatalog();
            if (opts?.closeSelectedArtistAfter) {
              setSelectedArtist(null);
            }
            showNotification(
              pickLang(language, {
                vi: 'Đã xóa hồ sơ artist.',
                en: 'Artist profile deleted.',
                ja: 'アーティストプロフィールを削除しました。',
                zh: '艺术家资料已删除。',
                ko: 'ì•„í‹°ìŠ¤íŠ¸ í”„ë¡œí•„ì„ ì‚­ì œí–ˆìŠµë‹ˆë‹¤.',
              })
            );
          }
        } finally {
          setReviewBusyId(null);
        }
      },
    });
  };

  const submitTrackReview = async (
    track: CatalogTrack,
    decision: 'published' | 'rejected' | 'changes_requested',
    note: string
  ) => {
    setReviewBusyId(track.id);
    try {
      if (await reviewCatalogTrack(track.id, decision, note)) {
        await loadCatalog();
        showNotification(
          pickLang(language, {
            vi: 'Đã cập nhật trạng thái bài hát.',
            en: 'Track status updated.',
            ja: '曲のステータスを更新しました。',
            zh: '歌曲状态已更新。',
            ko: 'ê³¡ ìƒíƒœë¥¼ ì—…ë°ì´íŠ¸í–ˆìŠµë‹ˆë‹¤.',
          })
        );
        return true;
      }
      return false;
    } finally {
      setReviewBusyId(null);
    }
  };

  const handleReviewTrack = async (
    track: CatalogTrack,
    decision: 'published' | 'rejected' | 'changes_requested'
  ) => {
    if (!isAdmin || reviewBusyId) return;
    if (decision !== 'published') {
      setReviewNoteInput(track.review_note || '');
      setReviewPrompt({ kind: 'track', track, decision });
      return;
    }
    await submitTrackReview(track, decision, '');
  };

  const handleConfirmReviewPrompt = async (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    const note = reviewNoteInput.trim();
    if (!reviewPrompt || !note || reviewBusyId) return;
    const ok =
      reviewPrompt.kind === 'artist'
        ? await submitArtistReview(
            reviewPrompt.artist,
            reviewPrompt.decision,
            note,
            reviewPrompt.closeSelectedArtistAfter
          )
        : await submitTrackReview(reviewPrompt.track, reviewPrompt.decision, note);
    if (ok) {
      setReviewPrompt(null);
      setReviewNoteInput('');
    }
  };

  const openTrackEditor = (track: CatalogTrack) => {
    setEditingTrack(track);
    setEditForm({
      title: track.title,
      artist: track.artist,
      album: track.album,
      trackNo: String(track.track_no || 1),
      coverUrl: track.cover_url || '',
    });
  };

  const handleEditLocalCover = async (file: File | null) => {
    if (!file || !file.type.startsWith('image/')) return;
    setEditCoverUploading(true);
    try {
      const compressed = await normalizeProfileImage(file, 'avatar');
      const url = await uploadImageToR2(
        'covers',
        myArtist?.id || editingTrack?.id || 'catalog',
        compressed
      );
      setEditForm(prev => ({ ...prev, coverUrl: url || compressed }));
      showNotification(
        pickLang(language, {
          vi: 'Đã cập nhật ảnh bìa. Bấm Lưu để áp dụng.',
          en: 'Cover updated. Press Save to apply.',
          ja: 'カバーを更新しました。保存を押してください。',
          zh: '封面已更新，点击保存应用。',
          ko: 'ì»¤ë²„ë¥¼ ì—…ë°ì´íŠ¸í–ˆìŠµë‹ˆë‹¤. ì €ìž¥ì„ ëˆ„ë¥´ì„¸ìš”.',
        })
      );
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không tải được ảnh bìa. Kiểm tra R2 hoặc chọn ảnh nhỏ hơn.',
          en: 'Could not upload the cover image. Check R2 or choose a smaller image.',
          ja: 'カバー画像をアップロードできませんでした。R2または画像サイズを確認してください。',
          zh: '无法上传封面图片。请检查 R2 或选择更小的图片。',
          ko: 'ì»¤ë²„ ì´ë¯¸ì§€ë¥¼ ì—…ë¡œë“œí•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤. R2 ë˜ëŠ” ë” ìž‘ì€ ì´ë¯¸ì§€ë¥¼ í™•ì¸í•˜ì„¸ìš”.',
        })
      );
    } finally {
      setEditCoverUploading(false);
    }
  };

  const openReviewTicket = () => {
    const pendingTracks = tracks.filter(track => track.status !== 'published');
    const lines = [
      myArtist
        ? `Hồ sơ artist: ${myArtist.stage_name} (${artistStatusLabel(myArtist.status, language)})`
        : 'Tôi chưa có hồ sơ artist và muốn được hướng dẫn kiểm duyệt.',
      '',
      pendingTracks.length > 0
        ? `Bài đang chờ duyệt (${pendingTracks.length}): ${pendingTracks.map(t => `${t.title} [${artistStatusLabel(t.status, language)}]`).join('; ')}`
        : 'Hiện chưa có bài nào đang chờ duyệt.',
      '',
      'Nhờ admin kiểm tra giúp. Cảm ơn!',
    ];
    setTicketTitle(
      myArtist
        ? `Yêu cầu kiểm duyệt: ${myArtist.stage_name}`
        : 'Yêu cầu kiểm duyệt hồ sơ Artist'
    );
    setTicketDescription(lines.join('\n'));
    setTicketOpen(true);
  };

  const handleSubmitReviewTicket = async (e: React.FormEvent) => {
    e.preventDefault();
    if (ticketSending) return;
    const email = (currentUser?.email || '').trim();
    const title = ticketTitle.trim();
    const description = ticketDescription.trim();
    if (!email) {
      showNotification(
        pickLang(language, {
          vi: 'Tài khoản chưa có email. Vui lòng cập nhật email trong hồ sơ trước khi gửi ticket.',
          en: 'Your account has no email. Add an email in your profile before sending a ticket.',
          ja: 'アカウントにメールがありません。プロフィールで設定してください。',
          zh: '账号没有邮箱，请先在个人资料中填写邮箱。',
          ko: 'ê³„ì •ì— ì´ë©”ì¼ì´ ì—†ìŠµë‹ˆë‹¤. í”„ë¡œí•„ì—ì„œ ì´ë©”ì¼ì„ ë¨¼ì € ì„¤ì •í•˜ì„¸ìš”.',
        })
      );
      return;
    }
    if (title.length < 4 || description.length < 10) {
      showNotification(
        pickLang(language, {
          vi: 'Tiêu đề tối thiểu 4 ký tự và nội dung tối thiểu 10 ký tự.',
          en: 'Title needs at least 4 characters and description at least 10.',
          ja: 'タイトルは4文字以上、内容は10文字以上必要です。',
          zh: '标题至少 4 个字符，内容至少 10 个字符。',
          ko: 'ì œëª©ì€ 4ìž ì´ìƒ, ë‚´ìš©ì€ 10ìž ì´ìƒì´ì–´ì•¼ í•©ë‹ˆë‹¤.',
        })
      );
      return;
    }
    setTicketSending(true);
    try {
      const result = await submitSupportTicket({
        email,
        category: 'other',
        title,
        description,
        appVersion: CURRENT_VERSION,
        platform: typeof navigator !== 'undefined' ? navigator.userAgent : 'unknown',
        username: currentUser?.username || '',
      });
      if (!result.ok || !result.ticketId) {
        throw new Error(result.error || 'ticket');
      }
      setTicketOpen(false);
      showNotification(
        pickLang(language, {
          vi: `Đã gửi yêu cầu kiểm duyệt. Mã ticket: ${result.ticketId}`,
          en: `Moderation request sent. Ticket ID: ${result.ticketId}`,
          ja: `審査リクエストを送信しました。チケットID: ${result.ticketId}`,
          zh: `已发送审核请求。工单号：${result.ticketId}`,
          ko: `ê²€í†  ìš”ì²­ì„ ë³´ëƒˆìŠµë‹ˆë‹¤. í‹°ì¼“ ID: ${result.ticketId}`,
        })
      );
    } catch (err: any) {
      showNotification(
        err?.message
          ? `${pickLang(language, { vi: 'Gửi ticket thất bại: ', en: 'Failed to send ticket: ', ja: 'チケット送信失敗: ', zh: '工单发送失败：', ko: '티켓 전송 실패: ' })}${err.message}`
          : pickLang(language, {
              vi: 'Gửi ticket thất bại. Thử lại sau.',
              en: 'Failed to send ticket. Try again later.',
              ja: 'チケット送信に失敗しました。後でもう一度お試しください。',
              zh: '工单发送失败，请稍后重试。',
              ko: 'í‹°ì¼“ ì „ì†¡ì— ì‹¤íŒ¨í–ˆìŠµë‹ˆë‹¤. ë‚˜ì¤‘ì— ë‹¤ì‹œ ì‹œë„í•˜ì„¸ìš”.',
            })
      );
    } finally {
      setTicketSending(false);
    }
  };

  const handleSaveTrackEdit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingTrack) return;
    const updated = await updateCatalogTrack(editingTrack.id, {
      title: editForm.title.trim(),
      artist: isAdmin ? editForm.artist.trim() : myArtist?.stage_name || editingTrack.artist,
      album: editForm.album.trim(),
      cover_url: sanitizeExternalUrl(editForm.coverUrl, { allowHttp: true }) || null,
    });
    if (updated) {
      setEditingTrack(null);
      await loadCatalog();
      showNotification(
        pickLang(language, {
          vi: isAdmin ? 'Đã cập nhật bài hát.' : 'Đã gửi lại bài hát để admin duyệt.',
          en: isAdmin ? 'Track updated.' : 'Track resubmitted for admin review.',
          ja: isAdmin ? '曲を更新しました。' : '曲を再送信しました。',
          zh: isAdmin ? '歌曲已更新。' : '歌曲已重新提交审核。',
          ko: isAdmin ? 'ê³¡ì„ ì—…ë°ì´íŠ¸í–ˆìŠµë‹ˆë‹¤.' : 'ê³¡ì„ ë‹¤ì‹œ ì œì¶œí–ˆìŠµë‹ˆë‹¤.',
        })
      );
    }
  };

  const handleFindArtwork = async () => {
    if (!form.album.trim() && !form.artist.trim()) return;
    setArtworkLoading(true);
    try {
      const album = form.album.trim();
      const artist = form.artist.trim();
      const queries = [
        { title: album || artist, artist, album },
        { title: album, artist: '', album },
        { title: artist, artist: '', album: '' },
      ].filter(query => query.title.trim());
      const seen = new Set<string>();
      let url: string | null = null;
      for (const query of queries) {
        const key = `${query.title}|${query.artist}|${query.album}`.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);
        url = await resolveTrackArtwork(query.title, query.artist, query.album || undefined);
        if (url) break;
      }
      if (url) {
        setForm(prev => ({ ...prev, coverUrl: url as string }));
      } else {
        showNotification(
          pickLang(language, {
            vi: 'Không tìm thấy ảnh bìa phù hợp.',
            en: 'No matching cover art found.',
            ja: '一致するカバー画像が見つかりません。',
            zh: '未找到匹配的封面。',
            ko: 'ì¼ì¹˜í•˜ëŠ” ì»¤ë²„ ì´ë¯¸ì§€ë¥¼ ì°¾ì§€ ëª»í–ˆìŠµë‹ˆë‹¤.',
          })
        );
      }
    } finally {
      setArtworkLoading(false);
    }
  };

  const handleLocalCover = async (file: File | null) => {
    if (!file || !file.type.startsWith('image/')) return;
    setCoverUploading(true);
    try {
      const compressed = await normalizeProfileImage(file, 'avatar');
      const url = await uploadImageToR2(
        'covers',
        myArtist?.id || 'catalog',
        compressed
      );
      setForm(prev => ({ ...prev, coverUrl: url || compressed }));
      showNotification(
        pickLang(language, {
          vi: 'Đã tải ảnh bìa từ máy.',
          en: 'Cover image uploaded from your device.',
          ja: '端末からカバー画像をアップロードしました。',
          zh: '已从本地上传封面图片。',
          ko: 'ê¸°ê¸°ì—ì„œ ì»¤ë²„ ì´ë¯¸ì§€ë¥¼ ì—…ë¡œë“œí–ˆìŠµë‹ˆë‹¤.',
        })
      );
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không tải được ảnh bìa. Kiểm tra R2 hoặc chọn ảnh nhỏ hơn.',
          en: 'Could not upload the cover image. Check R2 or choose a smaller image.',
          ja: 'カバー画像をアップロードできませんでした。R2または画像サイズを確認してください。',
          zh: '无法上传封面图片。请检查 R2 或选择更小的图片。',
          ko: 'ì»¤ë²„ ì´ë¯¸ì§€ë¥¼ ì—…ë¡œë“œí•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤. R2 ë˜ëŠ” ë” ìž‘ì€ ì´ë¯¸ì§€ë¥¼ í™•ì¸í•˜ì„¸ìš”.',
        })
      );
    } finally {
      setCoverUploading(false);
    }
  };

  const audioMimeFromName = (name: string): string => {
    const ext = name.split('.').pop()?.toLowerCase() || '';
    if (ext === 'm4a' || ext === 'mp4') return 'audio/mp4';
    if (ext === 'flac') return 'audio/flac';
    if (ext === 'wav') return 'audio/wav';
    if (ext === 'ogg') return 'audio/ogg';
    if (ext === 'opus') return 'audio/opus';
    if (ext === 'aac') return 'audio/aac';
    if (ext === 'webm') return 'audio/webm';
    return 'audio/mpeg';
  };

  const readPickedDesktopFile = async (
    path: string
  ): Promise<{ file: File; embeddedCoverUrl: string | null }> => {
    const extension = path.split('.').pop()?.toLowerCase() || '';
    const baseName = path.split(/[\\/]/).pop() || `track-${Date.now()}.mp3`;
    let sourcePath = path;
    let fileName = baseName;
    let mimeType = audioMimeFromName(baseName);
    let embeddedCoverUrl: string | null = null;

    try {
      const coverDataUrl = await invoke<string | null>('extract_audio_cover_data_url', { path });
      if (coverDataUrl) {
        let compressed = coverDataUrl;
        try {
          compressed = await compressProfileImageDataUrl(coverDataUrl, 'avatar');
        } catch {}
        const uploaded = await uploadImageToR2(
          'covers',
          myArtist?.id || currentUser?.id || 'catalog',
          compressed
        );
        embeddedCoverUrl = uploaded || (compressed.length <= 400_000 ? compressed : null);
      }
    } catch {}

    if (extension === 'mp3' || extension === 'mp4') {
      const result = await invoke<{
        path: string;
        file_name: string;
        mime_type: string;
        original_size_bytes: number;
        size_bytes: number;
      }>('transcode_catalog_upload', { inputPath: path });
      sourcePath = result.path;
      fileName = `${baseName.replace(/\.[^.]+$/, '')}.${extension === 'mp3' ? 'm4a' : 'webm'}`;
      mimeType = result.mime_type || mimeType;
    }

    const response = await fetch(convertFileSrc(sourcePath));
    if (!response.ok) throw new Error('read');
    const blob = await response.blob();
    return {
      file: new File([blob], fileName, { type: mimeType || blob.type || 'audio/mpeg' }),
      embeddedCoverUrl,
    };
  };

  const titleFromFile = (file: File): string =>
    file.name
      .replace(/\.[^.]+$/, '')
      .replace(/^\s*\d+\s*[-._)\s]+/, '')
      .trim() || 'Untitled';

  const addFilesToPendingTracks = async (files: File[]) => {
    const items: PendingCatalogTrack[] = [];
    for (const file of files) {
      items.push({
        id:
          typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
            ? crypto.randomUUID()
            : `pending_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
        title: titleFromFile(file),
        artist: form.artist.trim(),
        file,
        videoFile: null,
        durationSecs: await readAudioDuration(file),
        coverUrl: null,
      });
    }
    setPendingTracks(prev => [...prev, ...items]);
  };

  const handleAddDraftTrack = () => {
    if (!form.file || !form.title.trim()) return;
    setPendingTracks(prev => [
      ...prev,
      {
        id:
          typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
            ? crypto.randomUUID()
            : `pending_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
        title: form.title.trim(),
        artist: form.artist.trim(),
        file: form.file as File,
        videoFile: null,
        durationSecs: form.durationSecs,
        coverUrl: form.coverUrl.trim() || null,
      },
    ]);
    setForm(prev => ({ ...prev, title: '', file: null, durationSecs: 0 }));
  };

  const handlePendingCoverFile = async (trackId: string, file: File | null) => {
    if (!file || !file.type.startsWith('image/') || pendingCoverUploadingId) return;
    setPendingCoverUploadingId(trackId);
    try {
      const compressed = await normalizeProfileImage(file, 'avatar');
      const url = await uploadImageToR2(
        'covers',
        myArtist?.id || currentUser?.id || 'catalog',
        compressed
      );
      const coverUrl = url || compressed;
      setPendingTracks(prev =>
        prev.map(track =>
          track.id === trackId
            ? { ...track, coverUrl, coverManuallySet: true }
            : track
        )
      );
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không tải được ảnh bìa cho bài này.',
          en: 'Could not upload the cover for this track.',
          ja: 'この曲のカバーをアップロードできませんでした。',
          zh: '无法为这首歌曲上传封面。',
          ko: 'ì´ ê³¡ì˜ ì»¤ë²„ë¥¼ ì—…ë¡œë“œí•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
        })
      );
    } finally {
      setPendingCoverUploadingId(null);
    }
  };

  const updatePendingTrack = (trackId: string, patch: Partial<PendingCatalogTrack>) => {
    setPendingTracks(prev =>
      prev.map(track => (track.id === trackId ? { ...track, ...patch } : track))
    );
  };

  const addTrackDraft = () => {
    setPendingTracks(prev => [...prev, createBlankPendingTrack()]);
  };

  const removeTrackDraft = (trackId: string) => {
    setPendingTracks(prev => (prev.length <= 1 ? prev : prev.filter(track => track.id !== trackId)));
  };

  const applyTrackFile = async (
    trackId: string,
    file: File,
    embeddedCoverUrl: string | null = null
  ) => {
    const durationSecs = await readAudioDuration(file);
    setPendingTracks(prev =>
      prev.map(track =>
        track.id === trackId
          ? {
              ...track,
              file,
              durationSecs,
              title: track.title.trim() || titleFromFile(file),
              artist: track.artist.trim() || form.artist.trim(),
              coverUrl: track.coverManuallySet
                ? track.coverUrl
                : embeddedCoverUrl || null,
            }
          : track
      )
    );
  };

  const handlePickTrackFile = async (trackId: string) => {
    if (!isDesktopTauri || optimizingFile) return;
    const selected = await open({
      multiple: false,
      directory: false,
      filters: [{
        name: 'Audio',
        extensions: ['mp3', 'mp4', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac', 'webm'],
      }],
    }).catch(() => null);
    if (typeof selected !== 'string' || !selected) return;
    setOptimizingFile(true);
    try {
      const picked = await readPickedDesktopFile(selected);
      await applyTrackFile(trackId, picked.file, picked.embeddedCoverUrl);
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không đọc/chuyển mã được file.',
          en: 'Could not read or transcode the file.',
          ja: 'ファイルを読み込めませんでした。',
          zh: '无法读取或转换文件。',
          ko: 'íŒŒì¼ì„ ì½ê±°ë‚˜ ë³€í™˜í•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
        })
      );
    } finally {
      setOptimizingFile(false);
    }
  };

  const handlePickTrackVideo = async (trackId: string) => {
    if (!isDesktopTauri || optimizingFile) return;
    const selected = await open({
      multiple: false,
      directory: false,
      filters: [{ name: 'Video', extensions: ['mp4', 'webm'] }],
    }).catch(() => null);
    if (typeof selected !== 'string' || !selected) return;
    setOptimizingFile(true);
    try {
      const response = await fetch(convertFileSrc(selected));
      if (!response.ok) throw new Error('read');
      const blob = await response.blob();
      const fileName = selected.split(/[\\/]/).pop() || `video-${Date.now()}.mp4`;
      const mime = fileName.toLowerCase().endsWith('.webm') ? 'video/webm' : 'video/mp4';
      updatePendingTrack(trackId, {
        videoFile: new File([blob], fileName, { type: mime }),
      });
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không đọc được file video.',
          en: 'Could not read the video file.',
          ja: '動画ファイルを読み込めませんでした。',
          zh: '无法读取视频文件。',
          ko: 'ë¹„ë””ì˜¤ íŒŒì¼ì„ ì½ì„ ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
        })
      );
    } finally {
      setOptimizingFile(false);
    }
  };

  const handlePickSingleFile = async () => {
    if (!isDesktopTauri || optimizingFile) return;
    const selected = await open({
      multiple: false,
      directory: false,
      filters: [{
        name: 'Audio',
        extensions: ['mp3', 'mp4', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac', 'webm'],
      }],
    }).catch(() => null);
    if (typeof selected !== 'string' || !selected) return;

    setOptimizingFile(true);
    try {
      const picked = await readPickedDesktopFile(selected);
      const durationSecs = await readAudioDuration(picked.file, selected);
      setForm(prev => ({
        ...prev,
        file: picked.file,
        durationSecs,
        title: prev.title.trim() || titleFromFile(picked.file),
      }));
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không đọc/chuyển mã được file.',
          en: 'Could not read or transcode the file.',
          ja: 'ファイルを読み込めませんでした。',
          zh: '无法读取或转换文件。',
          ko: 'íŒŒì¼ì„ ì½ê±°ë‚˜ ë³€í™˜í•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
        })
      );
    } finally {
      setOptimizingFile(false);
    }
  };

  const handlePickAlbumFiles = async () => {
    if (!isDesktopTauri || optimizingFile) return;
    const selected = await open({
      multiple: true,
      directory: false,
      filters: [{
        name: 'Audio',
        extensions: ['mp3', 'mp4', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac', 'webm'],
      }],
    }).catch(() => null);
    const paths = Array.isArray(selected) ? selected : typeof selected === 'string' ? [selected] : [];
    if (paths.length === 0) return;

    setOptimizingFile(true);
    try {
      const files: File[] = [];
      for (const path of paths) {
        files.push((await readPickedDesktopFile(path)).file);
      }
      setForm(prev => ({ ...prev, file: null, durationSecs: 0 }));
      await addFilesToPendingTracks(files);
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Không đọc/chuyển mã được danh sách file.',
          en: 'Could not read or transcode the selected files.',
          ja: '選択したファイルを読み込めませんでした。',
          zh: '无法读取或转换所选文件。',
          ko: 'ì„ íƒí•œ íŒŒì¼ì„ ì½ê±°ë‚˜ ë³€í™˜í•  ìˆ˜ ì—†ìŠµë‹ˆë‹¤.',
        })
      );
    } finally {
      setOptimizingFile(false);
    }
  };

  const handleFile = async (file: File | null) => {
    if (!file) {
      setForm(prev => ({ ...prev, file: null, durationSecs: 0 }));
      return;
    }
    const durationSecs = await readAudioDuration(file);
    setForm(prev => ({
      ...prev,
      file,
      durationSecs,
      title: prev.title.trim() || titleFromFile(file),
    }));
  };

  const uploadCatalogOne = async (
    file: File,
    videoFile: File | null,
    title: string,
    trackNo: number,
    album: string,
    artist: string,
    coverUrl: string | null,
    description: string | null
  ) => {
    const durationSecs = await readAudioDuration(file);
    const created = await createCatalogTrack({
      title,
      artist,
      album,
      durationSecs,
      trackNo,
      coverUrl,
      description,
    });
    if (!created) throw new Error('track');
    const ticket = await createCatalogUploadTicket(created.track.id, file);
    if (!ticket) throw new Error('ticket');
    const uploaded = await uploadCatalogAudio(ticket, file);
    if (!uploaded) throw new Error('upload');
    const completed = await completeCatalogTrack(created.track.id, {
      durationSecs,
      coverUrl,
    });
    if (!completed) throw new Error('complete');

    if (videoFile) {
      const videoTicket = await createCatalogVideoUploadTicket(created.track.id, videoFile);
      if (!videoTicket) throw new Error('video-ticket');
      const videoUploaded = await uploadCatalogAudio(videoTicket, videoFile);
      if (!videoUploaded) throw new Error('video-upload');
      const videoCompleted = await completeCatalogVideo(created.track.id);
      if (!videoCompleted) throw new Error('video-complete');
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!canUpload || uploading) return;
    const tracksToUpload = pendingTracks.filter(track => track.file && track.title.trim());
    if (tracksToUpload.length === 0) return;
    const albumArtist = isAdmin
      ? form.artist.trim() || 'Unknown Artist'
      : myArtist?.stage_name || 'Unknown Artist';
    const album = form.album.trim() || 'Singles';
    const albumCover = form.coverUrl.trim() || null;

    setUploading(true);
    let successCount = 0;
    try {
      for (let i = 0; i < tracksToUpload.length; i += 1) {
        const track = tracksToUpload[i];
        try {
          await uploadCatalogOne(
            track.file as File,
            track.videoFile,
            track.title.trim(),
            i + 1,
            album,
            track.artist.trim() || albumArtist,
            track.coverUrl || albumCover,
            form.description.trim() || null
          );
          successCount += 1;
        } catch {}
      }
      setUploadOpen(false);
      setForm(EMPTY_FORM);
      setPendingTracks([createBlankPendingTrack()]);
      await loadCatalog();
      showNotification(
        pickLang(language, {
          vi: `Đã tải ${successCount}/${tracksToUpload.length} bài vào album "${album}".`,
          en: `Uploaded ${successCount}/${tracksToUpload.length} tracks to "${album}".`,
          ja: `「${album}」に ${successCount}/${tracksToUpload.length} 曲をアップロードしました。`,
          zh: `已上传 ${successCount}/${tracksToUpload.length} 首到专辑“${album}”。`,
          ko: `"${album}"ì— ${successCount}/${tracksToUpload.length}ê³¡ì„ ì—…ë¡œë“œí–ˆìŠµë‹ˆë‹¤.`,
        })
      );
    } finally {
      setUploading(false);
    }
  };

  const shellCls = isLight ? 'bg-transparent text-slate-900' : 'bg-transparent text-white';
  const cardCls = isLight ? 'bg-white border-slate-200' : 'bg-[#0c0c0c] border-white/[0.06]';
  const mutedCls = isLight ? 'text-slate-500' : 'text-zinc-400';

  const isSameCatalogTrack = (track: CatalogTrack): boolean => {
    if (!currentTrack) return false;
    if (currentTrack.id === track.id) return true;
    return (
      currentTrack.source === 'catalog' &&
      currentTrack.title.trim().toLowerCase() === track.title.trim().toLowerCase() &&
      currentTrack.artist.trim().toLowerCase() === track.artist.trim().toLowerCase()
    );
  };

  const renderTrackTable = (list: CatalogTrack[], embedded = false, albumContext?: CatalogAlbum) => {
    if (albumContext) {
      return (
        <div className="px-2 sm:px-5 pb-6">
          <div
            className={`grid grid-cols-[26px_minmax(0,1fr)_44px_32px] md:grid-cols-[30px_minmax(0,1fr)_96px_104px_52px_88px] items-center gap-2 sm:gap-3 px-2.5 sm:px-3 pb-2 mb-1.5 border-b text-[11px] font-medium uppercase tracking-wider ${
              isChristmasLight
                ? 'border-[#ccd9e7] text-slate-500'
                : isLight
                ? 'border-slate-900/10 text-slate-500'
                : isChristmasDark
                ? 'border-[#183428] text-emerald-100/55'
                : 'border-white/[0.08] text-zinc-400'
            }`}
          >
            <span className="text-center">#</span>
            <span>{pickLang(language, { vi: 'Tiêu đề', en: 'Title', ja: 'タイトル', zh: '标题', ko: '제목' })}</span>
            <span className="hidden md:block">{pickLang(language, { vi: 'Nguồn', en: 'Source', ja: 'ソース', zh: '来源', ko: '소스' })}</span>
            <span aria-hidden="true" className="hidden md:block" />
            <span className="flex justify-end" title={pickLang(language, { vi: 'Thời lượng', en: 'Duration', ja: '時間', zh: '时长', ko: '길이' })}>
              <Clock3 className="w-3.5 h-3.5" />
            </span>
            <span aria-hidden="true" />
          </div>
          <div className="space-y-0.5">
            {list.map((track, idx) => {
              const album = track.album_id ? albumById.get(track.album_id) : undefined;
              const rawCover = track.cover_url || album?.cover_url || albumContext.cover_url || null;
              const isCurrent = isSameCatalogTrack(track);
              const isBusy = busyTrackId === track.id;

              return (
                <div
                  key={track.id}
                  className={`grid grid-cols-[26px_minmax(0,1fr)_44px_32px] md:grid-cols-[30px_minmax(0,1fr)_96px_104px_52px_88px] items-center gap-2 sm:gap-3 px-2.5 sm:px-3 py-2 rounded-lg group transition-colors select-none ${
                    isCurrent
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
                  <button
                    type="button"
                    onClick={() => {
                      if (isCurrent && onTogglePlay) {
                        onTogglePlay();
                      } else {
                        void handlePlay(track);
                      }
                    }}
                    className="flex items-center justify-center cursor-pointer"
                  >
                    {isBusy ? (
                      <Loader2 className="w-3.5 h-3.5 animate-spin" style={{ color: accentColor }} />
                    ) : isCurrent && isPlaying ? (
                      <>
                        <span className="flex items-end justify-center gap-[2px] h-3.5 group-hover:hidden">
                          <span className="w-[2.5px] rounded-full animate-[pulse_0.8s_ease-in-out_infinite] h-3.5" style={{ backgroundColor: accentColor }} />
                          <span className="w-[2.5px] rounded-full animate-[pulse_1.2s_ease-in-out_infinite_200ms] h-2" style={{ backgroundColor: accentColor }} />
                          <span className="w-[2.5px] rounded-full animate-[pulse_0.9s_ease-in-out_infinite_400ms] h-3" style={{ backgroundColor: accentColor }} />
                        </span>
                        <Pause className={`w-3.5 h-3.5 fill-current hidden group-hover:block ${isLight ? 'text-slate-900' : 'text-white'}`} />
                      </>
                    ) : (
                      <>
                        <span
                          className={`text-xs tabular-nums group-hover:hidden ${
                            isCurrent ? 'font-bold' : isLight ? 'text-slate-500' : 'text-zinc-400'
                          }`}
                          style={{ color: isCurrent ? accentColor : undefined }}
                        >
                          {idx + 1}
                        </span>
                        <Play className={`w-3.5 h-3.5 fill-current hidden group-hover:block ml-0.5 ${isLight ? 'text-slate-900' : 'text-white'}`} />
                      </>
                    )}
                  </button>

                  <button
                    type="button"
                    onClick={() => {
                      if (isCurrent && onTogglePlay) {
                        onTogglePlay();
                      } else {
                        void handlePlay(track);
                      }
                    }}
                    className="flex items-center gap-3 min-w-0 text-left cursor-pointer"
                  >
                    <span
                      className={`w-10 h-10 rounded-md overflow-hidden shrink-0 flex items-center justify-center ${
                        isLight ? 'bg-slate-200/80' : 'bg-zinc-900'
                      }`}
                    >
                      {rawCover ? (
                        <img
                          src={optimizeThumbnailUrl(rawCover, track.id, 'thumb')}
                          alt={track.title}
                          referrerPolicy="no-referrer"
                          onLoad={applyCoverAutoZoom}
                          onError={e => handleImageError(e, track.id)}
                          className="w-full h-full object-cover"
                        />
                      ) : (
                        <Music className={`w-4 h-4 ${isLight ? 'text-slate-500' : 'text-zinc-600'}`} />
                      )}
                    </span>
                    <span className="min-w-0 flex-1">
                      <span
                        className={`text-[13.5px] font-medium truncate leading-snug block ${
                          isCurrent ? '' : isLight ? 'text-slate-900' : 'text-white'
                        }`}
                        style={isCurrent ? { color: accentColor } : undefined}
                      >
                        {track.title}
                      </span>
                      <span
                        className={`text-xs truncate leading-snug block ${
                          isLight
                            ? 'text-slate-600 group-hover:text-slate-900'
                            : 'text-zinc-400 group-hover:text-zinc-300'
                        }`}
                      >
                        {track.artist}
                      </span>
                      {track.review_note && (
                        <span className="block text-[10px] text-amber-300 truncate mt-0.5">
                          {pickLang(language, { vi: 'Admin: ', en: 'Admin: ', ja: '管理者: ', zh: '管理员：', ko: '관리자: ' })}
                          {track.review_note}
                        </span>
                      )}
                    </span>
                  </button>

                  <span className={`hidden md:block text-xs truncate ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                    Spytify
                  </span>

                  <div className="hidden md:flex items-center justify-center">
                    {track.status === 'published' ? (
                      <span
                        className={`inline-flex items-center gap-1.5 text-[10px] font-mono font-bold tracking-wide ${
                          isLight ? 'text-emerald-700' : 'text-emerald-400'
                        }`}
                        title={pickLang(language, { vi: 'Đã phát hành (Lossless)', en: 'Published (Lossless)', ja: '公開済み (Lossless)', zh: '已发布 (Lossless)', ko: '게시됨 (Lossless)' })}
                      >
                        <span
                          className={`w-[18px] h-[18px] rounded-full inline-flex items-center justify-center shrink-0 ${
                            isLight ? 'bg-emerald-600 text-white' : 'bg-emerald-500 text-black'
                          }`}
                        >
                          <Check className="w-3 h-3 stroke-[3]" />
                        </span>
                        <span className="uppercase">LOSSLESS</span>
                      </span>
                    ) : (
                      <span
                        className={`inline-flex text-[9px] font-semibold px-1.5 py-0.5 rounded border ${
                          track.status === 'rejected'
                            ? 'text-red-300 border-red-500/30 bg-red-500/10'
                            : track.status === 'changes_requested'
                            ? 'text-amber-300 border-amber-500/30 bg-amber-500/10'
                            : track.status === 'uploading'
                            ? 'text-zinc-300 border-zinc-500/30 bg-zinc-500/10'
                            : 'text-sky-300 border-sky-500/30 bg-sky-500/10'
                        }`}
                      >
                        {artistStatusLabel(track.status, language)}
                      </span>
                    )}
                  </div>

                  <span className={`text-right text-xs tabular-nums ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                    {Math.floor(track.duration_secs / 60)}:{String(track.duration_secs % 60).padStart(2, '0')}
                  </span>

                  <span className="flex items-center justify-end gap-0.5 opacity-100 sm:opacity-0 sm:group-hover:opacity-100 transition-opacity">
                    {isAdmin && ['published', 'pending', 'changes_requested', 'rejected'].includes(track.status) && (
                      <>
                        {track.status !== 'published' && (
                          <button
                            type="button"
                            onClick={() => void handleReviewTrack(track, 'published')}
                            disabled={reviewBusyId === track.id}
                            className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/10 cursor-pointer disabled:opacity-50"
                            title={pickLang(language, { vi: 'Duyệt phát hành', en: 'Approve & publish', ja: '承認して公開', zh: '通过并发布', ko: '승인 및 게시' })}
                          >
                            {reviewBusyId === track.id ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => void handleReviewTrack(track, 'changes_requested')}
                          disabled={reviewBusyId === track.id}
                          className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/10 cursor-pointer disabled:opacity-50"
                          title={pickLang(language, { vi: 'Yêu cầu chỉnh sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })}
                        >
                          <MessageSquare className="w-3.5 h-3.5" />
                        </button>
                        {track.status !== 'published' && (
                          <button
                            type="button"
                            onClick={() => void handleReviewTrack(track, 'rejected')}
                            disabled={reviewBusyId === track.id}
                            className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/10 cursor-pointer disabled:opacity-50"
                            title={pickLang(language, { vi: 'Từ chối', en: 'Reject', ja: '却下', zh: '拒绝', ko: '거절' })}
                          >
                            <X className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </>
                    )}
                    {(isAdmin || isTrackOwner(track)) && (
                      <button
                        type="button"
                        onClick={() => openTrackEditor(track)}
                        className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 cursor-pointer"
                        title={pickLang(language, { vi: 'Sửa bài', en: 'Edit track', ja: '曲を編集', zh: '编辑歌曲', ko: '곡 수정' })}
                      >
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                    )}
                    {(isAdmin || isTrackOwner(track)) && (
                      <button
                        type="button"
                        onClick={() => void handleDeleteTrack(track)}
                        className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-red-400 hover:bg-red-500/10 cursor-pointer"
                        title={pickLang(language, { vi: 'Xoá bài', en: 'Delete track', ja: '削除', zh: '删除', ko: '삭제' })}
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    )}
                  </span>
                </div>
              );
            })}
          </div>
        </div>
      );
    }

    return (
      <div className={embedded ? 'overflow-hidden' : `${cardCls} border rounded-2xl overflow-hidden`}>
      <div className={`grid grid-cols-[40px_1fr_120px_90px_80px] gap-3 px-4 py-2.5 text-[10px] uppercase tracking-wider font-semibold ${mutedCls} border-b ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
        <span>#</span>
        <span>{pickLang(language, { vi: 'Bài hát', en: 'Track', ja: '曲', zh: '歌曲', ko: '곡' })}</span>
        <span>{pickLang(language, { vi: 'Album', en: 'Album', ja: 'アルバム', zh: '专辑', ko: '앨범' })}</span>
        <span>{pickLang(language, { vi: 'Thời lượng', en: 'Duration', ja: '時間', zh: '时长', ko: '길이' })}</span>
        <span />
      </div>
      {list.map((track, index) => {
        const album = track.album_id ? albumById.get(track.album_id) : undefined;
        const cover = track.cover_url || album?.cover_url || null;
        return (
          <div
            key={track.id}
            className={`grid grid-cols-[40px_1fr_120px_90px_80px] gap-3 px-4 py-2.5 items-center text-xs border-b last:border-b-0 ${isLight ? 'border-slate-100 hover:bg-slate-50' : 'border-white/[0.05] hover:bg-white/[0.03]'}`}
          >
            <span className={`font-mono text-[11px] ${mutedCls}`}>{index + 1}</span>
            <button
              type="button"
              onClick={() => void handlePlay(track)}
              className="flex items-center gap-3 min-w-0 text-left cursor-pointer group"
            >
              <span className="relative w-9 h-9 rounded-lg overflow-hidden shrink-0 bg-black/30">
                {cover ? (
                  <img
                    src={optimizeThumbnailUrl(cover, track.id, 'thumb')}
                    alt={track.title}
                    className="w-full h-full object-cover"
                    onError={e => handleImageError(e, track.id)}
                  />
                ) : (
                  <span className="w-full h-full flex items-center justify-center"><Disc3 className={`w-4 h-4 ${mutedCls}`} /></span>
                )}
                <span className="absolute inset-0 bg-black/45 opacity-0 group-hover:opacity-100 flex items-center justify-center transition-opacity">
                  {busyTrackId === track.id ? <Loader2 className="w-3.5 h-3.5 text-white animate-spin" /> : <Play className="w-3.5 h-3.5 text-white fill-white" />}
                </span>
              </span>
              <span className="min-w-0">
                <span className="font-semibold truncate block">{track.title}</span>
                <span className={`text-[11px] truncate block ${mutedCls}`}>{track.artist}</span>
                {track.status !== 'published' && (
                  <span className={`inline-flex mt-1 text-[9px] font-semibold px-1.5 py-0.5 rounded border ${
                    track.status === 'rejected'
                      ? 'text-red-300 border-red-500/30 bg-red-500/10'
                      : track.status === 'changes_requested'
                      ? 'text-amber-300 border-amber-500/30 bg-amber-500/10'
                      : track.status === 'uploading'
                      ? 'text-zinc-300 border-zinc-500/30 bg-zinc-500/10'
                      : 'text-sky-300 border-sky-500/30 bg-sky-500/10'
                  }`}>
                    {artistStatusLabel(track.status, language)}
                  </span>
                )}
                {track.review_note && (
                  <span className="block text-[10px] text-amber-300 truncate mt-0.5">
                    {pickLang(language, { vi: 'Admin: ', en: 'Admin: ', ja: 'ç®¡ç†è€…: ', zh: 'ç®¡ç†å‘˜ï¼š', ko: 'ê´€ë¦¬ìž: ' })}{track.review_note}
                  </span>
                )}
              </span>
            </button>
            <span className={`truncate ${mutedCls}`}>{track.album || '—'}</span>
            <span className={`font-mono text-[11px] ${mutedCls}`}>
              {Math.floor(track.duration_secs / 60)}:{String(track.duration_secs % 60).padStart(2, '0')}
            </span>
            <span className="flex items-center justify-end gap-1">
              <button
                type="button"
                onClick={() => void handlePlay(track)}
                className="w-7 h-7 rounded-lg flex items-center justify-center hover:bg-white/10 cursor-pointer"
                title="Play"
              >
                <Play className="w-3.5 h-3.5" />
              </button>
              {isAdmin && ['published', 'pending', 'changes_requested', 'rejected'].includes(track.status) && (
                <>
                  {track.status !== 'published' && (
                  <button
                    type="button"
                    onClick={() => void handleReviewTrack(track, 'published')}
                    disabled={reviewBusyId === track.id}
                    className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer disabled:opacity-50"
                    title={pickLang(language, { vi: 'Duyệt phát hành', en: 'Approve & publish', ja: '承認して公開', zh: '通过并发布', ko: '승인 및 게시' })}
                  >
                    {reviewBusyId === track.id ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                  </button>
                  )}
                  <button
                    type="button"
                    onClick={() => void handleReviewTrack(track, 'changes_requested')}
                    disabled={reviewBusyId === track.id}
                    className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer disabled:opacity-50"
                    title={pickLang(language, { vi: 'Yêu cầu chỉnh sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })}
                  >
                    <MessageSquare className="w-3.5 h-3.5" />
                  </button>
                  {track.status !== 'published' && (
                  <button
                    type="button"
                    onClick={() => void handleReviewTrack(track, 'rejected')}
                    disabled={reviewBusyId === track.id}
                    className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer disabled:opacity-50"
                    title={pickLang(language, { vi: 'Từ chối', en: 'Reject', ja: '却下', zh: '拒绝', ko: '거절' })}
                  >
                    <X className="w-3.5 h-3.5" />
                  </button>
                  )}
                </>
              )}
              {(isAdmin || isTrackOwner(track)) && (
                <button
                  type="button"
                  onClick={() => openTrackEditor(track)}
                  className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer"
                  title={pickLang(language, { vi: 'Sửa bài', en: 'Edit track', ja: '曲を編集', zh: '编辑歌曲', ko: '곡 수정' })}
                >
                  <Pencil className="w-3.5 h-3.5" />
                </button>
              )}
              {(isAdmin || isTrackOwner(track)) && (
                <button
                  type="button"
                  onClick={() => void handleDeleteTrack(track)}
                  className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer"
                  title="Delete"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                </button>
              )}
            </span>
          </div>
        );
      })}
    </div>
    );
  };

  if (loading) {
    return (
      <SpyJamLoadingScreen
        themeMode={themeMode}
        seasonalTheme={seasonalTheme}
        liquidGlass={liquidGlass}
        accentColor={accentColor}
        overlay
        title="Spytify Artist"
      />
    );
  }

  return (
    <div className={`flex-1 w-full pb-0 select-none ${shellCls}`}>
      <div className={`${selectedAlbum ? 'w-full px-0 py-0 space-y-0' : 'max-w-7xl px-5 sm:px-7 py-6 space-y-7'} mx-auto`}>
        <div
          className={`relative overflow-hidden rounded-2xl border p-5 sm:p-6 transition-colors ${
            selectedAlbum ? 'hidden' : ''
          } ${
            isLight
              ? 'bg-gradient-to-br from-white via-slate-50/90 to-slate-100/70 border-slate-200/80 shadow-sm'
              : 'bg-[#0b0b0f] bg-gradient-to-b from-white/[0.03] to-transparent border-white/[0.06]'
          }`}
        >
          <div className="relative flex flex-col lg:flex-row lg:items-center lg:justify-between gap-4">
            <div className="flex items-center gap-3.5 min-w-0">
              <div
                className={`w-12 h-12 rounded-2xl flex items-center justify-center shrink-0 border shadow-lg ${
                  isLight
                    ? 'bg-slate-100 border-slate-200 text-slate-900'
                    : 'bg-[#141414] border-white/[0.08] text-white'
                }`}
              >
                <SpytifyArtistIcon className="w-7 h-7" />
              </div>
              <div className="min-w-0">
                <div className="flex items-center gap-2.5 flex-wrap">
                  <h1 className="text-xl sm:text-2xl font-black tracking-tight">Spytify Artist</h1>
                  <span
                    className={`px-2 py-0.5 rounded-full text-[10px] font-semibold border ${
                      isLight
                        ? 'bg-slate-100 border-slate-200 text-slate-600'
                        : 'bg-white/[0.06] border-white/[0.1] text-zinc-300'
                    }`}
                  >
                    {artists.length} {pickLang(language, { vi: 'nghệ sĩ', en: 'artists', ja: 'アーティスト', zh: '艺术家', ko: '아티스트' })}
                    {' · '}
                    {albums.length} album
                    {' · '}
                    {tracks.length} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                  </span>
                </div>
                <p className={`text-xs mt-1 ${mutedCls}`}>
                  {pickLang(language, {
                    vi: 'Kho nhạc độc quyền từ các nghệ sĩ của Spytify',
                    en: 'Exclusive catalog by Spytify artists',
                    ja: 'Spytify アーティスト専用カタログ',
                    zh: 'Spytify 艺术家专属曲库',
                    ko: 'Spytify 아티스트 전용 카탈로그',
                  })}
                </p>
              </div>
            </div>
            <div className="flex items-center gap-2.5 flex-wrap sm:flex-nowrap">
              <div
                className={`flex items-center gap-2 px-3.5 py-2 rounded-full border flex-1 sm:flex-initial transition-colors ${
                  isLight
                    ? 'bg-white border-slate-200 focus-within:border-slate-400'
                    : 'bg-[#060609] border-white/[0.08] focus-within:border-white/25'
                }`}
              >
                <Search className={`w-3.5 h-3.5 shrink-0 ${mutedCls}`} />
                <input
                  value={query}
                  onChange={e => setQuery(e.target.value)}
                  placeholder={pickLang(language, { vi: 'Tìm bài, album, ca sĩ...', en: 'Search tracks, albums, artists...', ja: '曲・アルバム・アーティストを検索...', zh: '搜索歌曲、专辑、歌手...', ko: '곡, 앨범, 아티스트 검색...' })}
                  className="bg-transparent outline-none text-xs w-full sm:w-52 placeholder:text-zinc-500"
                />
                {query && (
                  <button
                    type="button"
                    onClick={() => setQuery('')}
                    aria-label={pickLang(language, { vi: 'Xoá tìm kiếm', en: 'Clear search', ja: '検索をクリア', zh: '清除搜索', ko: '검색 지우기' })}
                    className={`p-0.5 rounded-full cursor-pointer transition-colors ${
                      isLight ? 'hover:bg-slate-200 text-slate-500' : 'hover:bg-white/15 text-zinc-400'
                    }`}
                  >
                    <X className="w-3 h-3" />
                  </button>
                )}
              </div>
              {canUpload ? (
                <button
                  type="button"
                  onClick={openUpload}
                  className={`px-4 py-2 rounded-full text-xs font-bold flex items-center gap-1.5 cursor-pointer shadow-lg transition-all hover:scale-[1.02] active:scale-[0.98] shrink-0 ${
                    isLight
                      ? 'bg-slate-900 text-white hover:bg-slate-800'
                      : 'bg-white text-zinc-950 hover:bg-zinc-200'
                  }`}
                >
                  <Plus className="w-4 h-4" />
                  {pickLang(language, { vi: 'Thêm bài', en: 'Add track', ja: '曲を追加', zh: '添加歌曲', ko: '곡 추가' })}
                </button>
              ) : !isAdmin ? (
                <button
                  type="button"
                  onClick={openArtistForm}
                  className={`px-4 py-2 rounded-full text-xs font-semibold flex items-center gap-1.5 cursor-pointer border transition-colors shrink-0 ${
                    isLight
                      ? 'border-slate-300 text-slate-800 hover:bg-slate-100'
                      : 'border-white/15 bg-white/[0.05] text-zinc-100 hover:bg-white/[0.1]'
                  }`}
                >
                  <UserRound className="w-4 h-4" />
                  {myArtist
                    ? pickLang(language, { vi: 'Hồ sơ Artist', en: 'Artist profile', ja: 'アーティスト情報', zh: '艺术家资料', ko: '아티스트 프로필' })
                    : pickLang(language, { vi: 'Đăng ký Artist', en: 'Become an artist', ja: 'アーティスト登録', zh: '申请成为艺术家', ko: '아티스트 등록' })}
                </button>
              ) : null}
            </div>
          </div>
        </div>

        {!isAdmin && (
          <div className={`${cardCls} border rounded-2xl p-3 space-y-2.5`}>
            {artistFormOpen ? (
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <span className="w-8 h-8 rounded-xl flex items-center justify-center" style={{ backgroundColor: `${accentColor}20`, color: accentColor }}>
                    <UserRound className="w-4 h-4" />
                  </span>
                  <h2 className="text-sm font-semibold">
                    {pickLang(language, { vi: 'Hồ sơ Artist', en: 'Artist profile', ja: 'アーティスト情報', zh: '艺术家资料', ko: '아티스트 프로필' })}
                  </h2>
                </div>
                <button
                  type="button"
                  onClick={() => setArtistFormOpen(false)}
                  disabled={artistSaving}
                  className="w-7 h-7 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            ) : myArtist ? (
              <div className="flex items-center justify-between gap-3 flex-wrap">
                <div className="flex items-center gap-3 min-w-0 flex-1">
                  <div className={`w-10 h-10 rounded-xl overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                    {myArtist.avatar_url ? (
                      <img src={myArtist.avatar_url} alt={myArtist.stage_name} className="w-full h-full object-cover" onError={e => handleImageError(e, myArtist.stage_name)} />
                    ) : (
                      <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-4 h-4" /></span>
                    )}
                  </div>
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5 flex-wrap">
                      <p className="text-sm font-semibold truncate">{myArtist.stage_name}</p>
                      {myArtist.status === 'approved' ? (
                        <span
                          className="inline-flex items-center text-emerald-400 shrink-0"
                          title={artistStatusLabel('approved', language)}
                        >
                          <BadgeCheck className="w-4 h-4" />
                        </span>
                      ) : (
                        <span className={`text-[10px] font-semibold px-2 py-0.5 rounded-md border ${
                          myArtist.status === 'rejected'
                            ? 'text-red-300 border-red-500/30 bg-red-500/10'
                            : myArtist.status === 'changes_requested'
                            ? 'text-amber-300 border-amber-500/30 bg-amber-500/10'
                            : 'text-sky-300 border-sky-500/30 bg-sky-500/10'
                        }`}>
                          {artistStatusLabel(myArtist.status, language)}
                        </span>
                      )}
                    </div>
                    <p className={`text-[11px] truncate ${mutedCls}`}>
                      {myArtist.bio || pickLang(language, { vi: 'Chưa có tiểu sử.', en: 'No bio yet.', ja: '自己紹介は未設定です。', zh: '暂无简介。', ko: '소개가 없습니다.' })}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-1.5 shrink-0">
                  <button
                    type="button"
                    onClick={openArtistForm}
                    className={`px-2.5 py-1.5 rounded-lg text-[11px] font-medium inline-flex items-center gap-1.5 cursor-pointer ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                  >
                    <Pencil className="w-3 h-3" />
                    {pickLang(language, { vi: 'Chỉnh sửa', en: 'Edit', ja: '編集', zh: '编辑', ko: '수정' })}
                  </button>
                  <button
                    type="button"
                    onClick={openReviewTicket}
                    className={`px-2.5 py-1.5 rounded-lg text-[11px] font-medium inline-flex items-center gap-1.5 cursor-pointer border ${isLight ? 'border-slate-200 bg-slate-50 hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}
                    title={pickLang(language, {
                      vi: 'Gửi ticket nhờ admin kiểm duyệt nhanh',
                      en: 'Send a ticket to request a faster review',
                      ja: '管理者に迅速な審査を依頼するチケットを送信',
                      zh: '发送工单请求管理员快速审核',
                      ko: 'ê´€ë¦¬ìžì—ê²Œ ë¹ ë¥¸ ê²€í† ë¥¼ ìš”ì²­í•˜ëŠ” í‹°ì¼“ ë³´ë‚´ê¸°',
                    })}
                  >
                    <Send className="w-3 h-3" />
                    {pickLang(language, { vi: 'Gửi ticket', en: 'Send ticket', ja: 'チケット', zh: '工单', ko: '티켓' })}
                  </button>
                </div>
              </div>
            ) : (
              <div className="flex items-center justify-between gap-3 flex-wrap">
                <div className="flex items-center gap-2.5 min-w-0">
                  <span className="w-8 h-8 rounded-xl flex items-center justify-center shrink-0" style={{ backgroundColor: `${accentColor}20`, color: accentColor }}>
                    <UserRound className="w-4 h-4" />
                  </span>
                  <div className="min-w-0">
                    <h2 className="text-sm font-semibold">
                      {pickLang(language, { vi: 'Đăng ký Artist', en: 'Become an artist', ja: 'アーティスト登録', zh: '申请成为艺术家', ko: '아티스트 등록' })}
                    </h2>
                    <p className={`text-[11px] truncate ${mutedCls}`}>
                      {pickLang(language, {
                        vi: 'Gửi hồ sơ để admin xét duyệt quyền đăng nhạc.',
                        en: 'Submit your profile for admin review to upload music.',
                        ja: '管理者の承認を得て音楽をアップロードします。',
                        zh: '提交资料并通过管理员审核后即可上传音乐。',
                        ko: 'ê´€ë¦¬ìž ìŠ¹ì¸ í›„ ìŒì•…ì„ ì—…ë¡œë“œí•  ìˆ˜ ìžˆìŠµë‹ˆë‹¤.',
                      })}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-1.5 shrink-0">
                  <button
                    type="button"
                    onClick={openArtistForm}
                    className="px-3 py-1.5 rounded-lg text-[11px] font-semibold inline-flex items-center gap-1.5 cursor-pointer"
                    style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                  >
                    <Plus className="w-3.5 h-3.5" />
                    {pickLang(language, { vi: 'Đăng ký ngay', en: 'Register', ja: '登録する', zh: '立即申请', ko: '등록하기' })}
                  </button>
                  <button
                    type="button"
                    onClick={openReviewTicket}
                    className={`px-2.5 py-1.5 rounded-lg text-[11px] font-medium inline-flex items-center gap-1.5 cursor-pointer border ${isLight ? 'border-slate-200 bg-slate-50 hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}
                  >
                    <Send className="w-3 h-3" />
                    {pickLang(language, { vi: 'Gửi ticket', en: 'Send ticket', ja: 'チケット', zh: '工单', ko: '티켓' })}
                  </button>
                </div>
              </div>
            )}

            {myArtist?.review_note && !artistFormOpen && (
              <div className="rounded-xl border border-amber-500/25 bg-amber-500/10 px-3 py-1.5 text-[11px] text-amber-200">
                <span className="font-semibold">
                  {pickLang(language, { vi: 'Ghi chú từ admin: ', en: 'Admin note: ', ja: '管理者からのメモ: ', zh: '管理员备注：', ko: '관리자 메모: ' })}
                </span>
                {myArtist.review_note}
              </div>
            )}

            {myArtist && myArtist.status !== 'approved' && !artistFormOpen && (
              <p className={`text-[11px] ${mutedCls}`}>
                {myArtist.status === 'pending'
                  ? pickLang(language, { vi: 'Hồ sơ đang chờ admin duyệt.', en: 'Your profile is waiting for admin review.', ja: '管理者の承認待ちです。', zh: '资料正在等待管理员审核。', ko: '관리자 승인을 기다리는 중입니다.' })
                  : pickLang(language, { vi: 'Bạn có thể chỉnh sửa và gửi duyệt lại hồ sơ.', en: 'You can edit your profile and submit it again.', ja: '修正して再申請できます。', zh: '你可以修改并重新提交资料。', ko: '수정 후 다시 제출할 수 있습니다.' })}
              </p>
            )}

            {artistFormOpen && (
              <form onSubmit={handleSubmitArtist} className="space-y-2.5">
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                  <label className="text-xs">
                    <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tên nghệ sĩ *', en: 'Stage name *', ja: 'アーティスト名 *', zh: '艺名 *', ko: '활동명 *' })}</span>
                    <input value={artistForm.stageName} onChange={e => setArtistForm(prev => ({ ...prev, stageName: e.target.value }))} required maxLength={80} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                  </label>
                  <div className="text-xs">
                    <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Ảnh đại diện', en: 'Avatar', ja: 'アバター', zh: '头像', ko: '아바타' })}</span>
                    <div className="flex items-center gap-2">
                      <div className={`w-9 h-9 rounded-full overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                        {artistForm.avatarUrl ? (
                          <img src={artistForm.avatarUrl} alt="" className="w-full h-full object-cover" onError={e => handleImageError(e, artistForm.stageName)} />
                        ) : (
                          <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-4 h-4" /></span>
                        )}
                      </div>
                      <input value={artistForm.avatarUrl} onChange={e => setArtistForm(prev => ({ ...prev, avatarUrl: e.target.value }))} placeholder="https://..." className={`flex-1 min-w-0 px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                    </div>
                    <label className={`mt-1.5 inline-flex px-2.5 py-1 rounded-lg text-[10px] font-medium items-center gap-1.5 cursor-pointer ${artistAvatarUploading ? 'opacity-50 pointer-events-none' : ''} ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}>
                      {artistAvatarUploading ? <Loader2 className="w-3 h-3 animate-spin" /> : <Upload className="w-3 h-3" />}
                      {pickLang(language, { vi: 'Chọn ảnh từ máy', en: 'Choose image', ja: '画像を選択', zh: '选择图片', ko: '이미지 선택' })}
                      <input
                        type="file"
                        accept="image/*"
                        className="hidden"
                        onChange={e => {
                          void handleArtistAvatarFile(e.target.files?.[0] || null);
                          e.currentTarget.value = '';
                        }}
                      />
                    </label>
                  </div>
                </div>
                <label className="block text-xs">
                  <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Giới thiệu', en: 'Bio', ja: '自己紹介', zh: '简介', ko: '소개' })}</span>
                  <textarea value={artistForm.bio} onChange={e => setArtistForm(prev => ({ ...prev, bio: e.target.value }))} maxLength={2000} rows={2} className={`w-full px-3 py-2 rounded-xl border outline-none resize-y ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                </label>
                <div className="flex items-center justify-end gap-2">
                  <button type="button" onClick={() => setArtistFormOpen(false)} disabled={artistSaving} className={`px-3 py-2 rounded-xl text-xs font-medium cursor-pointer ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'}`}>
                    {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
                  </button>
                  <button type="submit" disabled={artistSaving || !artistForm.stageName.trim()} className="px-3 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer disabled:opacity-50" style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}>
                    {artistSaving ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Send className="w-3.5 h-3.5" />}
                    {pickLang(language, { vi: 'Gửi hồ sơ', en: 'Submit profile', ja: '申請する', zh: '提交资料', ko: '프로필 제출' })}
                  </button>
                </div>
              </form>
            )}
          </div>
        )}

        {isAdmin && pendingArtistSubmissions.length > 0 && (
          <div className={`${cardCls} border rounded-2xl p-4 space-y-3`}>
            <div className="flex items-center gap-2">
              <ShieldCheck className="w-4 h-4" style={{ color: accentColor }} />
              <h2 className="text-sm font-semibold">
                {pickLang(language, { vi: 'Kiểm duyệt hồ sơ Artist', en: 'Artist profile moderation', ja: 'アーティスト審査', zh: '艺术家资料审核', ko: '아티스트 프로필 심사' })}
              </h2>
              <span className={`text-[10px] px-2 py-0.5 rounded-md ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'} ${mutedCls}`}>{pendingArtistSubmissions.length}</span>
            </div>
            <div className="space-y-2">
              {pendingArtistSubmissions.map(artist => (
                <div
                  key={artist.id}
                  onClick={() => {
                    setSelectedArtist(artist);
                    setExpandedArtistAlbumId(null);
                  }}
                  className={`rounded-xl border px-3 py-2.5 cursor-pointer transition-colors ${isLight ? 'border-slate-200 bg-slate-50 hover:bg-slate-100' : 'border-white/[0.07] bg-white/[0.03] hover:bg-white/[0.06]'}`}
                >
                  <div className="flex items-start justify-between gap-3 flex-wrap">
                    <div className="flex items-center gap-2.5 min-w-0">
                      <div className={`w-9 h-9 rounded-lg overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                        {artist.avatar_url ? (
                          <img src={artist.avatar_url} alt={artist.stage_name} className="w-full h-full object-cover transition-transform duration-300 group-hover:scale-105" onError={e => handleImageError(e, artist.stage_name)} />
                        ) : (
                          <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-4 h-4" /></span>
                        )}
                      </div>
                      <div className="min-w-0">
                        <p className="text-xs font-semibold truncate">{artist.stage_name}</p>
                        <p className={`text-[10px] truncate ${mutedCls}`}>{artist.user_id}{artist.bio ? ` · ${artist.bio}` : ''}</p>
                      </div>
                    </div>
                    <div className="flex items-center gap-1.5 shrink-0" onClick={e => e.stopPropagation()}>
                      <span className="text-[10px] font-medium px-2 py-0.5 rounded-md border text-sky-300 border-sky-500/30 bg-sky-500/10">
                        {artistStatusLabel(artist.status, language)}
                      </span>
                      <button type="button" onClick={() => void handleReviewArtist(artist, 'approved')} disabled={reviewBusyId === artist.id} className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer disabled:opacity-50" title={pickLang(language, { vi: 'Duyệt', en: 'Approve', ja: '承認', zh: '通过', ko: '승인' })}>
                        {reviewBusyId === artist.id ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                      </button>
                      <button type="button" onClick={() => void handleReviewArtist(artist, 'changes_requested')} disabled={reviewBusyId === artist.id} className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer disabled:opacity-50" title={pickLang(language, { vi: 'Yêu cầu sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })}>
                        <MessageSquare className="w-3.5 h-3.5" />
                      </button>
                      <button type="button" onClick={() => void handleReviewArtist(artist, 'rejected')} disabled={reviewBusyId === artist.id} className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer disabled:opacity-50" title={pickLang(language, { vi: 'Từ chối', en: 'Reject', ja: '却下', zh: '拒绝', ko: '거절' })}>
                        <X className="w-3.5 h-3.5" />
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setSelectedArtist(artist);
                          setExpandedArtistAlbumId(null);
                        }}
                        className="w-7 h-7 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 flex items-center justify-center cursor-pointer"
                        title={pickLang(language, { vi: 'Quản lý artist / album / bài hát', en: 'Manage artist / albums / tracks', ja: 'アーティスト管理', zh: '管理艺术家', ko: '아티스트 관리' })}
                      >
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>
                  {artist.review_note && <p className="text-[10px] text-amber-300 mt-1.5">{pickLang(language, { vi: 'Ghi chú: ', en: 'Note: ', ja: 'メモ: ', zh: '备注：', ko: '메모: ' })}{artist.review_note}</p>}
                </div>
              ))}
            </div>
          </div>
        )}

        {filteredArtists.length > 0 && !selectedAlbum && (
          <div className="space-y-3.5">
            <div className="flex items-center justify-between gap-2">
              <h2 className="text-base sm:text-lg font-extrabold tracking-tight flex items-center gap-2">
                <SpytifyBrandLogo className="w-5 h-5 rounded-md" iconClassName="w-full h-full" accentColor={accentColor} />
                {pickLang(language, { vi: 'Nghệ sĩ Spytify', en: 'Spytify Artists', ja: 'Spytify アーティスト', zh: 'Spytify 艺术家', ko: 'Spytify 아티스트' })}
              </h2>
              {activeBrowseArtist && (
                <button
                  type="button"
                  onClick={() => {
                    setArtistFilter(null);
                    setSelectedAlbumId(null);
                  }}
                  className={`text-[11px] font-medium px-2.5 py-1 rounded-full flex items-center gap-1 cursor-pointer transition-colors ${isLight ? 'bg-slate-200/80 hover:bg-slate-300/80 text-slate-700' : 'bg-white/[0.08] hover:bg-white/[0.14] text-zinc-200'}`}
                >
                  <X className="w-3 h-3" />
                  {pickLang(language, { vi: 'Bỏ lọc', en: 'Clear filter', ja: 'フィルター解除', zh: '清除筛选', ko: '필터 해제' })}
                </button>
              )}
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4 xl:grid-cols-4 2xl:grid-cols-5 gap-6 sm:gap-7">
              {filteredArtists.map(artist => {
                const active = activeBrowseArtist?.id === artist.id;
                const albumCount = albums.filter(album => albumBelongsToArtist(album, artist)).length;
                const count = tracks.filter(track => trackBelongsToArtist(track, artist)).length;
                return (
                  <div
                    key={artist.id}
                    onClick={() => {
                      setArtistFilter(prev => (prev === artist.id ? null : artist.id));
                      setSelectedAlbumId(null);
                      window.setTimeout(() => {
                        const el = document.querySelector('[data-catalog-album-section]') as HTMLElement | null;
                        el?.scrollIntoView({ behavior: 'smooth', block: 'start' });
                      }, 80);
                    }}
                    className={`rounded-2xl p-4 text-center cursor-pointer relative group transition-all duration-300 ${
                      active
                        ? isLight
                          ? 'bg-white shadow-md'
                          : 'bg-white/[0.08]'
                        : isLight
                          ? 'bg-transparent hover:bg-white/80'
                          : 'bg-transparent hover:bg-white/[0.06]'
                    }`}
                    style={undefined}
                  >
                    {isAdmin && (
                      <button
                        type="button"
                        onClick={e => {
                          e.stopPropagation();
                          setSelectedArtist(artist);
                          setExpandedArtistAlbumId(null);
                        }}
                        className="absolute top-2.5 right-2.5 z-20 w-7 h-7 rounded-full bg-black/75 border border-white/15 text-white opacity-0 group-hover:opacity-100 hover:bg-black flex items-center justify-center cursor-pointer transition-opacity shadow-md"
                        title={pickLang(language, { vi: 'Quản lý hồ sơ artist', en: 'Manage artist profile', ja: 'アーティスト管理', zh: '管理艺术家', ko: '아티스트 관리' })}
                      >
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                    )}
                    <div
                      className={`w-full aspect-square rounded-full overflow-hidden shadow-lg shadow-black/40 relative ring-2 transition-all duration-300 group-hover:scale-[1.02] ${
                        isLight ? 'bg-slate-100 ring-slate-200' : 'bg-[#09090c] ring-white/10'
                      }`}
                      style={active ? { boxShadow: `0 0 0 2.5px ${accentColor}, 0 10px 26px ${accentColor}30` } : undefined}
                    >
                      {artist.avatar_url ? (
                        <img src={artist.avatar_url} alt={artist.stage_name} className="w-full h-full object-cover transition-transform duration-300 group-hover:scale-105" onError={e => handleImageError(e, artist.stage_name)} />
                      ) : (
                        <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-8 h-8" /></span>
                      )}
                    </div>
                    <div className="pt-2.5 px-0.5">
                      <div className="flex items-center justify-center gap-1 min-w-0">
                        <p className="text-[13px] font-bold truncate">{artist.stage_name}</p>
                        {artist.status === 'approved' && (
                          <BadgeCheck className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
                        )}
                      </div>
                      <p className={`text-[11px] truncate mt-0.5 ${mutedCls}`}>
                        {albumCount} album · {count} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                      </p>
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        )}

        {catalogAuthError || (albums.length === 0 && tracks.length === 0) ? (
          <div className={`${cardCls} border rounded-2xl p-10 text-center`}>
            <Disc3 className={`w-8 h-8 mx-auto mb-3 ${mutedCls}`} />
            <p className="text-sm font-semibold">
              {catalogAuthError
                ? pickLang(language, { vi: 'Phiên API hết hạn.', en: 'API session expired.', ja: 'APIセッションが切れました。', zh: 'API 会话已过期。', ko: 'API 세션이 만료되었습니다.' })
                : pickLang(language, { vi: 'Kho nhạc đang trống.', en: 'Your library is empty.', ja: 'ライブラリは空です。', zh: '音乐库为空。', ko: '라이브러리가 비어 있습니다.' })}
            </p>
            {catalogAuthError ? (
              <button
                type="button"
                onClick={() => onApiAuthRequired?.()}
                className="mt-3 px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                {pickLang(language, { vi: 'Đăng nhập lại', en: 'Sign in again', ja: '再ログイン', zh: '重新登录', ko: '다시 로그인' })}
              </button>
            ) : (
              <p className={`text-xs mt-1 ${mutedCls}`}>
                {isAdmin
                  ? pickLang(language, { vi: 'Bấm "Thêm bài" để upload file audio đầu tiên.', en: 'Click "Add track" to upload your first audio file.', ja: '「曲を追加」から最初の音声をアップロードしてください。', zh: '点击“添加歌曲”上传第一个音频。', ko: '"곡 추가"로 첫 오디오를 업로드하세요.' })
                  : pickLang(language, { vi: 'Admin chưa thêm bài nào vào kho nhạc.', en: 'No tracks have been added by the admin yet.', ja: '管理者はまだ曲を追加していません。', zh: '管理员尚未添加歌曲。', ko: '관리자가 아직 곡을 추가하지 않았습니다.' })}
              </p>
            )}
          </div>
        ) : (
          <div className={selectedAlbum ? 'space-y-0' : 'space-y-4'}>
            {!selectedAlbum && query.trim().length > 0 && filteredTracks.length > 0 && (
              <div className={`${cardCls} border rounded-2xl overflow-hidden`}>
                <div className={`px-4 py-2.5 border-b text-xs font-semibold flex items-center justify-between ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
                  <span>{pickLang(language, { vi: 'Kết quả bài hát', en: 'Matching tracks', ja: '一致する曲', zh: '匹配歌曲', ko: '검색된 곡' })} ({filteredTracks.length})</span>
                </div>
                {renderTrackTable(filteredTracks, true)}
              </div>
            )}

            <div className={selectedAlbum ? 'space-y-0' : 'space-y-3'} data-catalog-album-section="true">
              <div className={`flex items-center justify-between gap-2 flex-wrap ${selectedAlbum ? 'hidden' : ''}`}>
                <div className="flex items-center gap-2 min-w-0">
                  <h2 className="inline-flex items-center gap-2 text-base sm:text-lg font-extrabold tracking-tight truncate">
                    <SpytifyBrandLogo className="w-5 h-5 rounded-md" iconClassName="w-full h-full" accentColor={accentColor} />
                    {activeBrowseArtist
                      ? `${pickLang(language, { vi: 'Album của', en: 'Albums by', ja: 'アルバム:', zh: '专辑：', ko: '앨범:' })} ${activeBrowseArtist.stage_name}`
                      : pickLang(language, { vi: 'Spytify Album', en: 'Spytify Album', ja: 'Spytify アルバム', zh: 'Spytify 专辑', ko: 'Spytify 앨범' })}{' '}
                    ({filteredAlbums.length})
                  </h2>
                  {activeBrowseArtist && activeBrowseArtist.status === 'approved' && (
                    <BadgeCheck className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
                  )}
                </div>
                <div className="flex items-center gap-1.5">
                  {isAdmin && activeBrowseArtist && (
                    <button
                      type="button"
                      onClick={() => {
                        setSelectedArtist(activeBrowseArtist);
                        setExpandedArtistAlbumId(null);
                      }}
                      className={`text-[10px] px-2.5 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                    >
                      <Pencil className="w-3 h-3" />
                      {pickLang(language, { vi: 'Quản lý hồ sơ', en: 'Manage profile', ja: '管理', zh: '管理资料', ko: '프로필 관리' })}
                    </button>
                  )}
                  {activeBrowseArtist && (
                    <button
                      type="button"
                      onClick={() => {
                        setArtistFilter(null);
                        setSelectedAlbumId(null);
                      }}
                      className={`text-[10px] px-2.5 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                    >
                      <X className="w-3 h-3" />
                      {pickLang(language, { vi: 'Tất cả album', en: 'All albums', ja: 'すべて表示', zh: '全部专辑', ko: '전체 앨범' })}
                    </button>
                  )}
                </div>
              </div>

              {filteredAlbums.length === 0 && orphanArtistTracks.length === 0 ? (
                <div className={`rounded-xl border px-4 py-6 text-center text-xs ${isLight ? 'border-slate-200 bg-slate-50' : 'border-white/[0.06] bg-white/[0.02]'} ${mutedCls}`}>
                  {pickLang(language, {
                    vi: 'Chưa có album phù hợp.',
                    en: 'No matching albums.',
                    ja: '一致するアルバムがありません。',
                    zh: '没有匹配的专辑。',
                    ko: 'ì¼ì¹˜í•˜ëŠ” ì•¨ë²”ì´ ì—†ìŠµë‹ˆë‹¤.',
                  })}
                </div>
              ) : (
                <div className={`grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4 xl:grid-cols-4 2xl:grid-cols-5 gap-6 sm:gap-7 pt-7 sm:pt-9 ${selectedAlbum ? 'hidden' : ''}`}>
                  {filteredAlbums.map((album, albumIndex) => {
                    const albumTracks = tracks.filter(track => trackBelongsToAlbum(track, album));
                    const pendingCount = albumTracks.filter(track => track.status !== 'published').length;
                    const cardAccentHex = ['#ff9e7d', '#d79eff', '#ffe066', '#a8b4ff', '#7ee8a2', '#ff9ebc', '#7fd4ff', '#ffc078'][albumIndex % 8];
                    const primaryCover = album.cover_url ? optimizeThumbnailUrl(album.cover_url, album.id, 'card') : null;
                    const altCovers = albumTracks
                      .map(t => (t.cover_url ? optimizeThumbnailUrl(t.cover_url, t.id, 'card') : null))
                      .filter((u): u is string => Boolean(u));
                    const layer2Cover = altCovers[0] || primaryCover;
                    const layer3Cover = altCovers[1] || primaryCover;
                    return (
                      <div
                        key={album.id}
                        onClick={() => setSelectedAlbumId(prev => (prev === album.id ? null : album.id))}
                        className={`relative hover:z-30 group cursor-pointer rounded-2xl p-4 transition-all duration-300 flex flex-col ${
                          isLight
                            ? 'bg-transparent hover:bg-white/85 hover:shadow-md'
                            : 'bg-transparent hover:bg-white/[0.06]'
                        }`}
                      >
                        <div data-keep-dark="true" className="relative aspect-square w-full shrink-0 mb-3.5">
                          {/* Layer 3 (Back-most tilted obsidian folder sleeve) */}
                          <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#181820] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.45)] pointer-events-none z-[1] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.96] transition-all duration-300 ease-out group-hover:opacity-100 group-hover:translate-x-3.5 group-hover:-translate-y-2.5 group-hover:rotate-[4.5deg] group-hover:scale-100">
                            {layer3Cover && (
                              <img src={layer3Cover} alt="" aria-hidden="true" referrerPolicy="no-referrer" className="w-full h-full object-cover opacity-45 brightness-75" />
                            )}
                            <div className="absolute inset-0 bg-gradient-to-b from-black/20 to-black/75" />
                          </div>

                          {/* Layer 2 (Middle tilted obsidian folder sleeve) */}
                          <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#121219] border border-white/[0.16] shadow-[0_12px_28px_rgba(0,0,0,0.55)] pointer-events-none z-[2] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.98] transition-all duration-300 ease-out group-hover:opacity-100 group-hover:translate-x-2 group-hover:-translate-y-1 group-hover:rotate-[2.2deg] group-hover:scale-100">
                            {layer2Cover && (
                              <img src={layer2Cover} alt="" aria-hidden="true" referrerPolicy="no-referrer" className="w-full h-full object-cover opacity-70 brightness-90" />
                            )}
                            <div className="absolute inset-0 bg-gradient-to-b from-black/10 to-black/65" />
                          </div>

                          {/* Peeking Spinning Glossy Black Vinyl Disc */}
                          <div className="absolute top-0 left-1/2 -translate-x-1/2 w-[88%] aspect-square rounded-full pointer-events-none z-[5] opacity-0 translate-y-2 scale-90 transition-all duration-500 ease-out group-hover:opacity-100 group-hover:-translate-y-[36%] group-hover:scale-100 shadow-[0_12px_32px_rgba(0,0,0,0.92)]">
                            <div
                              className="spytify-vinyl-disc relative w-full h-full rounded-full overflow-hidden flex items-center justify-center"
                              style={{ backgroundColor: '#08080c' }}
                            >
                              {primaryCover && (
                                <img src={primaryCover} alt="" aria-hidden="true" referrerPolicy="no-referrer" className="absolute inset-0 w-full h-full object-cover opacity-[0.2] saturate-125 scale-105" />
                              )}
                              <div
                                className="absolute inset-0 rounded-full pointer-events-none"
                                style={{
                                  background: 'repeating-radial-gradient(circle at center, rgba(6,6,10,0.92) 0px, rgba(6,6,10,0.92) 1.5px, rgba(34,34,46,0.72) 2.5px, rgba(8,8,12,0.94) 4px)',
                                }}
                              />
                              <div className="absolute inset-[14%] rounded-full border border-white/[0.12] pointer-events-none" />
                              <div
                                className="w-[54%] h-[54%] rounded-full overflow-hidden relative flex items-center justify-center shadow-[0_0_0_2px_rgba(0,0,0,0.88),0_0_0_3px_rgba(255,255,255,0.22)]"
                                style={{ background: `radial-gradient(circle at 35% 30%, ${cardAccentHex}, #14141c 88%)` }}
                              >
                                {primaryCover && (
                                  <img src={primaryCover} alt="" aria-hidden="true" referrerPolicy="no-referrer" className="absolute inset-0 w-full h-full object-cover" />
                                )}
                                <span className="absolute inset-[7%] rounded-full border border-white/25 pointer-events-none" />
                                <span className="w-[16%] h-[16%] rounded-full ring-1 ring-white/35 shadow-inner z-10" style={{ backgroundColor: '#09090c' }} />
                              </div>
                            </div>
                            <div className="absolute inset-0 rounded-full pointer-events-none ring-1 ring-white/20" />
                          </div>

                          {/* Front Album Cover */}
                          <div className="relative z-10 w-full h-full rounded-2xl overflow-hidden bg-[#141414] shadow-lg ring-1 ring-white/10 transition-transform duration-300 ease-out group-hover:-translate-x-1 group-hover:translate-y-0.5 group-hover:scale-[1.01]">
                            {primaryCover ? (
                              <img
                                src={primaryCover}
                                alt={album.title}
                                className="w-full h-full object-cover transition-transform duration-300 group-hover:scale-105"
                                onLoad={applyCoverAutoZoom}
                                onError={e => handleImageError(e, album.id)}
                              />
                            ) : (
                              <div className="w-full h-full flex items-center justify-center"><Disc3 className={`w-10 h-10 ${mutedCls}`} /></div>
                            )}
                            <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/50 via-transparent to-black/15" />
                            {/* Top-Left Pure Spytify Brand Badge */}
                            <span
                              className="absolute top-2.5 left-2.5 z-10 w-6 h-6 rounded-full flex items-center justify-center shadow-md"
                              style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                            >
                              <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                            </span>
                            {pendingCount > 0 && (
                              <span className="absolute top-2.5 right-2.5 z-10 px-1.5 py-0.5 rounded-full bg-black/75 backdrop-blur-md border border-sky-400/40 text-[9px] font-semibold text-sky-300">
                                {pendingCount} {pickLang(language, { vi: 'chờ duyệt', en: 'pending', ja: '保留', zh: '待审', ko: '대기' })}
                              </span>
                            )}
                            {/* Bottom Split Colored Title Ribbon */}
                            <div className="absolute inset-x-0 bottom-2.5 z-10 flex items-stretch gap-1.5">
                              <span className="w-1.5 shrink-0" style={{ backgroundColor: cardAccentHex }} />
                              <div
                                className="flex-1 min-w-0 px-2.5 py-1 shadow-md"
                                style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                              >
                                <p className="text-xs sm:text-[13px] font-black tracking-tight leading-tight truncate">
                                  {album.title}
                                </p>
                              </div>
                            </div>
                            <button
                              type="button"
                              disabled={albumTracks.length === 0}
                              onClick={e => {
                                e.stopPropagation();
                                const first = albumTracks[0];
                                if (first) void handlePlay(first);
                              }}
                              className="absolute right-2.5 bottom-12 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-[0_8px_20px_rgba(0,0,0,0.6)] opacity-0 translate-y-1.5 group-hover:opacity-100 group-hover:translate-y-0 transition-all duration-200 hover:scale-105 active:scale-95 cursor-pointer disabled:opacity-40"
                              style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                              title={pickLang(language, { vi: 'Phát album', en: 'Play album', ja: 'アルバムを再生', zh: '播放专辑', ko: '앨범 재생' })}
                            >
                              <Play className="w-4 h-4 fill-current ml-0.5" />
                            </button>
                          </div>
                        </div>
                        <div className={`px-0.5 flex items-center justify-between gap-2 text-xs ${mutedCls}`}>
                          <span className="truncate font-semibold">{album.artist}</span>
                          <span className="shrink-0">
                            {albumTracks.length} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                          </span>
                        </div>
                      </div>
                    );
                  })}

                  {orphanArtistTracks.length > 0 && (
                    <div
                      onClick={() => setSelectedAlbumId(prev => (prev === '__singles__' ? null : '__singles__'))}
                      className={`rounded-xl border overflow-hidden group cursor-pointer transition-colors ${cardCls} ${
                        selectedAlbumId === '__singles__' ? 'ring-1' : 'hover:border-white/20'
                      }`}
                      style={selectedAlbumId === '__singles__' ? { borderColor: accentColor, boxShadow: `0 0 0 1px ${accentColor}` } : undefined}
                    >
                      <div className="aspect-square bg-black/30 flex items-center justify-center">
                        <Disc3 className={`w-8 h-8 ${mutedCls}`} />
                      </div>
                      <div className="p-2.5">
                        <p className="text-xs font-semibold truncate">
                          {pickLang(language, { vi: 'Singles / Bài lẻ', en: 'Singles', ja: 'シングル', zh: '单曲', ko: '싱글' })}
                        </p>
                        <p className={`text-[11px] truncate ${mutedCls}`}>{activeBrowseArtist?.stage_name}</p>
                        <p className={`text-[10px] mt-0.5 ${mutedCls}`}>
                          {orphanArtistTracks.length} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                        </p>
                      </div>
                    </div>
                  )}
                </div>
              )}

              {selectedAlbum && (() => {
                const firstTrackWithCover = selectedAlbumTracks.find(t => t.cover_url)?.cover_url || null;
                const heroCoverUrl = selectedAlbum.cover_url
                  ? optimizeThumbnailUrl(selectedAlbum.cover_url, selectedAlbum.id, 'hero')
                  : firstTrackWithCover
                  ? optimizeThumbnailUrl(firstTrackWithCover, selectedAlbum.id, 'hero')
                  : null;
                const distinctTrackCovers = Array.from(
                  new Set(
                    selectedAlbumTracks
                      .map(t => (t.cover_url ? optimizeThumbnailUrl(t.cover_url, t.id, 'card') : null))
                      .filter((u): u is string => Boolean(u))
                  )
                );
                const layer2Cover = distinctTrackCovers[0] || heroCoverUrl;
                const layer3Cover = distinctTrackCovers[1] || heroCoverUrl;
                const albumArtistObj = artists.find(a => albumBelongsToArtist(selectedAlbum, a)) || null;
                const isSelectedAlbumPlaying = Boolean(
                  isPlaying && currentTrack && selectedAlbumTracks.some(t => isSameCatalogTrack(t))
                );
                const q = albumQuery.trim().toLowerCase();
                const visibleAlbumTracks = q
                  ? selectedAlbumTracks.filter(
                      t =>
                        t.title.toLowerCase().includes(q) ||
                        t.artist.toLowerCase().includes(q)
                    )
                  : selectedAlbumTracks;

                return (
                <div
                  className={`relative w-full rounded-2xl overflow-visible border transition-colors ${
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
                    <div aria-hidden="true" className="absolute inset-0 pointer-events-none overflow-hidden rounded-t-2xl">
                      {heroCoverUrl ? (
                        <img
                          src={heroCoverUrl}
                          alt=""
                          referrerPolicy="no-referrer"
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
                        <span>{pickLang(language, { vi: 'Quay lại tất cả Album', en: 'Back to all albums', ja: 'アルバム一覧に戻る', zh: '返回全部专辑', ko: '앨범 목록으로 돌아가기' })}</span>
                      </button>
                    </div>

                    {/* Main Hero Content: Clean Square Cover -> Tilted 3-Layer Vinyl Fan on Hover */}
                    <div className="relative z-10 flex flex-col sm:flex-row items-center sm:items-end gap-6 sm:gap-8">
                      <div
                        data-keep-dark="true"
                        onClick={() => {
                          setUploadOpen(true);
                          setForm(prev => ({ ...prev, album: selectedAlbum.title, artist: selectedAlbum.artist, coverUrl: selectedAlbum.cover_url || '', description: selectedAlbum.description || '' }));
                        }}
                        onMouseEnter={() => setIsDetailCoverHovered(true)}
                        onMouseLeave={() => setIsDetailCoverHovered(false)}
                        title={pickLang(language, { vi: 'Nhấn để đổi ảnh bìa hoặc chỉnh sửa album', en: 'Click to edit cover or album details', ja: 'カバーまたはアルバムを編集', zh: '点击编辑封面或专辑', ko: '커버 또는 앨범 편집' })}
                        className="relative w-48 h-48 sm:w-56 sm:h-56 lg:w-[252px] lg:h-[252px] shrink-0 group/cover cursor-pointer"
                      >
                        {/* Layer 3 (Back-most tilted obsidian sleeve on hover) */}
                        <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#181820] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.45)] pointer-events-none z-[1] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.96] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-4 group-hover/cover:-translate-y-3 group-hover/cover:rotate-[4.5deg] group-hover/cover:scale-100">
                          {layer3Cover && (
                            <img
                              src={layer3Cover}
                              alt=""
                              aria-hidden="true"
                              referrerPolicy="no-referrer"
                              onLoad={applyCoverAutoZoom}
                              className="w-full h-full object-cover object-center opacity-45 brightness-75"
                            />
                          )}
                          <div className="absolute inset-0 bg-gradient-to-b from-black/20 to-black/75" />
                        </div>

                        {/* Layer 2 (Middle tilted obsidian sleeve on hover) */}
                        <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#121219] border border-white/[0.16] shadow-[0_12px_28px_rgba(0,0,0,0.55)] pointer-events-none z-[2] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.98] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-2 group-hover/cover:-translate-y-1.5 group-hover/cover:rotate-[2.2deg] group-hover/cover:scale-100">
                          {layer2Cover && (
                            <img
                              src={layer2Cover}
                              alt=""
                              aria-hidden="true"
                              referrerPolicy="no-referrer"
                              onLoad={applyCoverAutoZoom}
                              className="w-full h-full object-cover object-center opacity-70 brightness-90"
                            />
                          )}
                          <div className="absolute inset-0 bg-gradient-to-b from-black/10 to-black/65" />
                        </div>

                        {/* Peeking Spinning Glossy Black Vinyl Record Disc */}
                        <div className="absolute top-0 left-1/2 -translate-x-1/2 w-[88%] aspect-square rounded-full pointer-events-none z-[5] opacity-0 translate-y-2 scale-90 transition-all duration-500 ease-out group-hover/cover:opacity-100 group-hover/cover:-translate-y-[36%] group-hover/cover:scale-100 shadow-[0_12px_32px_rgba(0,0,0,0.92)]">
                          <div className="spytify-vinyl-disc relative w-full h-full rounded-full overflow-hidden flex items-center justify-center" style={{ backgroundColor: '#08080c' }}>
                            {heroCoverUrl && (
                              <img src={heroCoverUrl} alt="" aria-hidden="true" referrerPolicy="no-referrer" className="absolute inset-0 w-full h-full object-cover object-center opacity-[0.2] saturate-125 scale-105" />
                            )}
                            <div
                              className="absolute inset-0 rounded-full pointer-events-none"
                              style={{
                                background: 'repeating-radial-gradient(circle at center, rgba(6,6,10,0.92) 0px, rgba(6,6,10,0.92) 1.5px, rgba(34,34,46,0.72) 2.5px, rgba(8,8,12,0.94) 4px)',
                              }}
                            />
                            <div className="absolute inset-[14%] rounded-full border border-white/[0.12] pointer-events-none" />
                            <div
                              className="w-[54%] h-[54%] rounded-full overflow-hidden relative flex items-center justify-center shadow-[0_0_0_2px_rgba(0,0,0,0.88),0_0_0_3px_rgba(255,255,255,0.22)]"
                              style={{ background: `radial-gradient(circle at 35% 30%, ${accentColor}, #14141c 88%)` }}
                            >
                              {heroCoverUrl && (
                                <img src={heroCoverUrl} alt="" aria-hidden="true" referrerPolicy="no-referrer" onLoad={applyCoverAutoZoom} className="absolute inset-0 w-full h-full object-cover object-center" />
                              )}
                              <span className="absolute inset-[7%] rounded-full border border-white/25 pointer-events-none" />
                              <span className="w-[16%] h-[16%] rounded-full ring-1 ring-white/35 shadow-inner z-10" style={{ backgroundColor: '#09090c' }} />
                            </div>
                          </div>
                          <div
                            className="absolute inset-0 rounded-full pointer-events-none ring-1 ring-white/20"
                            style={{
                              background: 'conic-gradient(from 35deg, transparent 0deg, rgba(255,255,255,0.24) 28deg, transparent 62deg, transparent 195deg, rgba(255,255,255,0.14) 225deg, transparent 262deg)',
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
                              onLoad={applyCoverAutoZoom}
                              onError={e => handleImageError(e, selectedAlbum.id)}
                              className="w-full h-full object-cover object-center"
                            />
                          ) : (
                            <Disc3 className="w-16 h-16" style={{ color: accentColor }} />
                          )}
                          <div className="absolute inset-y-0 left-0 w-2 bg-gradient-to-r from-white/[0.14] via-black/35 to-transparent pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                          <div className="absolute inset-x-0 top-0 h-2 bg-gradient-to-b from-black/45 to-transparent pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                          <div className="absolute inset-0 bg-gradient-to-tr from-black/25 via-transparent to-white/[0.08] pointer-events-none opacity-0 group-hover/cover:opacity-100 transition-opacity duration-300" />
                          <div className="absolute inset-0 opacity-0 group-hover/cover:opacity-100 bg-black/55 backdrop-blur-[2px] flex flex-col items-center justify-center gap-1.5 text-white transition-opacity">
                            <Pencil className="w-5 h-5" />
                            <span className="text-xs font-medium">
                              {pickLang(language, { vi: 'Đổi ảnh bìa', en: 'Edit cover', ja: 'カバーを変更', zh: '更换封面', ko: '커버 변경' })}
                            </span>
                          </div>
                        </div>
                      </div>

                      <div className="flex-1 min-w-0 w-full space-y-2 text-center sm:text-left">
                        <p className={`text-xs font-semibold ${isLight ? 'text-slate-600' : 'text-white/85'}`}>
                          {pickLang(language, { vi: 'Album Nghệ sĩ Spytify', en: 'Spytify Artist Album', ja: 'Spytify アーティスト・アルバム', zh: 'Spytify 艺术家专辑', ko: 'Spytify 아티스트 앨범' })}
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
                        <p className={`text-xs sm:text-sm max-w-2xl line-clamp-2 mx-auto sm:mx-0 ${isLight ? 'text-slate-600' : 'text-white/70'}`}>
                          {pickLang(language, {
                            vi: selectedAlbum.description || `Tuyển tập những bài hát của ${selectedAlbum.artist}`,
                            en: selectedAlbum.description || `All tracks by ${selectedAlbum.artist}`,
                            ja: selectedAlbum.description || `${selectedAlbum.artist} の楽曲をまとめました`,
                            zh: selectedAlbum.description || `${selectedAlbum.artist} 的全部歌曲`,
                            ko: selectedAlbum.description || `${selectedAlbum.artist}의 모든 곡`,
                          })}
                        </p>
                        <div className={`flex flex-wrap items-center justify-center sm:justify-start gap-x-2 gap-y-1 text-xs pt-1 ${isLight ? 'text-slate-600' : 'text-white/75'}`}>
                          <span className="inline-flex items-center gap-1.5">
                            {albumArtistObj?.avatar_url ? (
                              <img
                                src={albumArtistObj.avatar_url}
                                alt={selectedAlbum.artist}
                                className={`w-5 h-5 rounded-full object-cover ring-1 ${isLight ? 'ring-slate-900/15' : 'ring-white/20'}`}
                                onError={e => handleImageError(e, selectedAlbum.artist)}
                              />
                            ) : (
                              <span
                                className={`w-5 h-5 rounded-full inline-flex items-center justify-center text-[10px] font-bold ring-1 ${isLight ? 'ring-slate-900/15' : 'ring-white/20'}`}
                                style={{ backgroundColor: `${accentColor}40`, color: '#ffffff' }}
                              >
                                {selectedAlbum.artist.slice(0, 1).toUpperCase()}
                              </span>
                            )}
                            <span className={`font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                              {selectedAlbum.artist}
                            </span>
                          </span>
                          <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                          <span>{selectedAlbumTracks.length} {pickLang(language, { vi: 'bài hát', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}</span>
                          <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                          <span>{Math.round(selectedAlbumTotalSecs / 60)} {pickLang(language, { vi: 'phút', en: 'min', ja: '分', zh: '分钟', ko: '분' })}</span>
                          {selectedAlbumTracks.length > 0 && (
                            <>
                              <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                              <span className={`inline-flex items-center gap-1 font-medium tabular-nums ${isLight ? 'text-emerald-700' : 'text-emerald-400'}`}>
                                <CheckCircle2 className="w-3.5 h-3.5" />
                                <span>{selectedAlbumPublishedCount}/{selectedAlbumTracks.length}</span>
                              </span>
                            </>
                          )}
                        </div>
                      </div>
                    </div>
                  </div>

                  {/* Action Bar (Play Circle + Clean Icon Controls + Search) */}
                  <div className="px-5 sm:px-7 py-4 flex items-center justify-between gap-3 flex-wrap bg-transparent">
                    <div className="flex items-center gap-2.5 sm:gap-3.5">
                      <button
                        type="button"
                        disabled={selectedAlbumTracks.length === 0}
                        onClick={() => {
                          if (isSelectedAlbumPlaying && onTogglePlay) {
                            onTogglePlay();
                          } else {
                            const first = selectedAlbumTracks[0];
                            if (first) void handlePlay(first);
                          }
                        }}
                        className={`w-12 h-12 sm:w-14 sm:h-14 rounded-full flex items-center justify-center hover:scale-105 active:scale-95 transition-transform cursor-pointer disabled:opacity-40 disabled:hover:scale-100 ${
                          isLight ? 'shadow-[0_8px_22px_rgba(15,23,42,0.16)]' : 'shadow-[0_8px_24px_rgba(0,0,0,0.45)]'
                        }`}
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                        title={
                          isSelectedAlbumPlaying
                            ? pickLang(language, { vi: 'Tạm dừng', en: 'Pause', ja: '一時停止', zh: '暂停', ko: '일시정지' })
                            : pickLang(language, { vi: 'Phát album', en: 'Play album', ja: 'アルバムを再生', zh: '播放专辑', ko: '앨범 재생' })
                        }
                      >
                        {isSelectedAlbumPlaying ? (
                          <Pause className="w-5 h-5 sm:w-6 sm:h-6 fill-current" />
                        ) : (
                          <Play className="w-5 h-5 sm:w-6 sm:h-6 fill-current ml-0.5" />
                        )}
                      </button>

                      <button
                        type="button"
                        disabled={selectedAlbumTracks.length === 0}
                        onClick={() => { const pool = selectedAlbumTracks; if (pool.length === 0) return; const pick = pool[Math.floor(Math.random() * pool.length)]; void handlePlay(pick); }}
                        className={`w-10 h-10 rounded-full flex items-center justify-center transition-colors cursor-pointer disabled:opacity-35 ${
                          isChristmasLight
                            ? 'text-slate-600 hover:text-slate-950 hover:bg-[#e2ebf4]'
                            : isLight
                            ? 'text-slate-600 hover:text-slate-950 hover:bg-slate-900/[0.06]'
                            : isChristmasDark
                            ? 'text-emerald-100/70 hover:text-white hover:bg-[#143024]'
                            : 'text-zinc-400 hover:text-white hover:bg-white/[0.07]'
                        }`}
                        title={pickLang(language, { vi: 'Phát ngẫu nhiên', en: 'Shuffle play', ja: 'シャッフル再生', zh: '随机播放', ko: '랜덤 재생' })}
                      >
                        <Shuffle className="w-5 h-5" />
                      </button>

                      <button
                        type="button"
                        onClick={() => {
                          setUploadOpen(true);
                          setForm(prev => ({ ...prev, album: selectedAlbum.title, artist: selectedAlbum.artist }));
                        }}
                        className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                          isChristmasLight
                            ? 'bg-white/85 hover:bg-white border-[#ccd9e7] hover:border-[#9eb7cf] text-slate-700 hover:text-slate-950 shadow-sm'
                            : isLight
                            ? 'bg-white/75 hover:bg-white border-slate-900/12 hover:border-slate-900/25 text-slate-700 hover:text-slate-950 shadow-sm'
                            : isChristmasDark
                            ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/80 hover:text-white hover:bg-[#143024]'
                            : 'border-white/15 hover:border-white/40 text-zinc-300 hover:text-white hover:bg-white/[0.06]'
                        }`}
                        title={pickLang(language, { vi: 'Thêm bài hát', en: 'Add track', ja: '曲を追加', zh: '添加歌曲', ko: '곡 추가' })}
                      >
                        <FolderPlus className="w-4 h-4" />
                      </button>

                      <button
                        type="button"
                        onClick={() => {
                          setUploadOpen(true);
                          setForm(prev => ({ ...prev, album: selectedAlbum.title, artist: selectedAlbum.artist, coverUrl: selectedAlbum.cover_url || '', description: selectedAlbum.description || '' }));
                        }}
                        className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                          isChristmasLight
                            ? 'bg-white/85 hover:bg-white border-[#ccd9e7] hover:border-[#9eb7cf] text-slate-700 hover:text-slate-950 shadow-sm'
                            : isLight
                            ? 'bg-white/75 hover:bg-white border-slate-900/12 hover:border-slate-900/25 text-slate-700 hover:text-slate-950 shadow-sm'
                            : isChristmasDark
                            ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/80 hover:text-white hover:bg-[#143024]'
                            : 'border-white/15 hover:border-white/40 text-zinc-300 hover:text-white hover:bg-white/[0.06]'
                        }`}
                        title={pickLang(language, { vi: 'Sửa album', en: 'Edit album', ja: 'アルバムを編集', zh: '编辑专辑', ko: '앨범 편집' })}
                      >
                        <Pencil className="w-4 h-4" />
                      </button>

                      {isAdmin && (
                        <button
                          type="button"
                          onClick={() => void handleDeleteAlbum(selectedAlbum)}
                          className={`w-9 h-9 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
                            isChristmasLight
                              ? 'bg-white/85 border-[#ccd9e7] hover:border-red-500/40 text-slate-600 hover:text-red-600 hover:bg-red-50 shadow-sm'
                              : isLight
                              ? 'bg-white/75 border-slate-900/12 hover:border-red-500/40 text-slate-600 hover:text-red-600 hover:bg-red-50 shadow-sm'
                              : isChristmasDark
                              ? 'border-[#1e4232] hover:border-red-500/45 text-emerald-100/65 hover:text-red-400 hover:bg-red-500/10'
                              : 'border-white/15 hover:border-red-500/40 text-zinc-400 hover:text-red-400 hover:bg-red-500/10'
                          }`}
                          title={pickLang(language, { vi: 'Xoá album', en: 'Delete album', ja: 'アルバムを削除', zh: '删除专辑', ko: '앨범 삭제' })}
                        >
                          <Trash2 className="w-4 h-4" />
                        </button>
                      )}
                    </div>

                    {selectedAlbumTracks.length > 0 && (
                      <div className="relative w-44 sm:w-56">
                        <Search
                          className={`w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none ${
                            isLight ? 'text-slate-400' : isChristmasDark ? 'text-emerald-200/50' : 'text-zinc-400'
                          }`}
                        />
                        <input
                          type="text"
                          value={albumQuery}
                          onChange={e => setAlbumQuery(e.target.value)}
                          placeholder={pickLang(language, { vi: 'Tìm trong album...', en: 'Search in album...', ja: 'アルバム内を検索...', zh: '在专辑中搜索...', ko: '앨범 내 검색...' })}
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
                        {albumQuery && (
                          <button
                            type="button"
                            onClick={() => setAlbumQuery('')}
                            className={`absolute right-2 top-1/2 -translate-y-1/2 p-0.5 cursor-pointer ${isLight ? 'text-slate-400 hover:text-slate-800' : 'text-zinc-400 hover:text-white'}`}
                          >
                            <X className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </div>
                    )}
                  </div>

                  {visibleAlbumTracks.length === 0 ? (
                    <div className="px-2 sm:px-5 pb-6">
                      <p className={`px-4 py-8 text-center text-xs ${mutedCls}`}>
                        {selectedAlbumTracks.length === 0
                          ? pickLang(language, { vi: 'Album chưa có bài hát.', en: 'No tracks in this album.', ja: 'アルバムに曲がありません。', zh: '专辑暂无歌曲。', ko: '앨범에 곡이 없습니다.' })
                          : pickLang(language, { vi: 'Không tìm thấy bài hát phù hợp.', en: 'No matching tracks found.', ja: '一致する曲が見つかりません。', zh: '未找到匹配的歌曲。', ko: '일치하는 곡을 찾을 수 없습니다.' })}
                      </p>
                    </div>
                  ) : (
                    renderTrackTable(visibleAlbumTracks, true, selectedAlbum)
                  )}
                </div>
                );
              })()}

              {selectedAlbumId === '__singles__' && orphanArtistTracks.length > 0 && (
                <div className={`rounded-2xl border overflow-hidden ${isLight ? 'border-slate-200 bg-slate-50/70' : 'border-white/[0.08] bg-white/[0.02]'}`}>
                  <div className={`flex items-center justify-between gap-3 px-4 py-3 border-b ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
                    <div className="min-w-0">
                      <p className="text-sm font-semibold truncate">
                        {pickLang(language, { vi: 'Singles / Bài lẻ', en: 'Singles', ja: 'シングル', zh: '单曲', ko: '싱글' })}
                      </p>
                      <p className={`text-[11px] truncate ${mutedCls}`}>
                        {activeBrowseArtist?.stage_name} · {orphanArtistTracks.length} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => setSelectedAlbumId(null)}
                      className="w-7 h-7 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer shrink-0"
                    >
                      <X className="w-4 h-4" />
                    </button>
                  </div>
                  {renderTrackTable(orphanArtistTracks, true)}
                </div>
              )}
            </div>
          </div>
        )}
      </div>

      {canUpload && uploadOpen && (
        <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4" onClick={() => !uploading && setUploadOpen(false)}>
          <form
            onSubmit={handleSubmit}
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-3xl rounded-2xl border p-5 shadow-2xl flex flex-col max-h-[92vh] ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-center justify-between gap-3 mb-4 shrink-0">
              <div className="flex items-center gap-2">
                <span className="w-9 h-9 rounded-xl flex items-center justify-center" style={{ backgroundColor: `${accentColor}20`, color: accentColor }}>
                  <SpyJamIcon className="w-5 h-5" />
                </span>
                <h3 className="text-sm font-semibold">
                                      {pickLang(language, { vi: 'Tạo Album trên nền tảng Spytify', en: 'Create Album on Spytify', ja: 'Spytify でアルバムを作成', zh: '在 Spytify 上创建专辑', ko: 'Spytify에서 앨범 만들기' })}
                </h3>
              </div>
              <button type="button" onClick={() => setUploadOpen(false)} disabled={uploading} className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="space-y-3 shrink-0">
              <div className="grid grid-cols-2 gap-3">
                <label className="text-xs">
                  <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tên album *', en: 'Album name *', ja: 'アルバム名 *', zh: '专辑名 *', ko: '앨범명 *' })}</span>
                  <input value={form.album} onChange={e => setForm(prev => ({ ...prev, album: e.target.value }))} required className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                </label>
                <label className="text-xs">
                  <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Nghệ sĩ *', en: 'Artist *', ja: 'アーティスト *', zh: '艺术家 *', ko: '아티스트 *' })}</span>
                  <input
                    value={isAdmin ? form.artist : myArtist?.stage_name || ''}
                    onChange={e => setForm(prev => ({ ...prev, artist: e.target.value }))}
                    disabled={!isAdmin}
                    required
                    className={`w-full px-3 py-2 rounded-xl border outline-none disabled:opacity-60 ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                  />
                </label>
              </div>

              <div className="flex items-center gap-3">
                <div className={`w-14 h-14 rounded-xl overflow-hidden border shrink-0 ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                  {form.coverUrl ? (
                    <img src={form.coverUrl} alt="cover" className="w-full h-full object-cover" onError={e => handleImageError(e, form.album)} />
                  ) : (
                    <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><ImageIcon className="w-5 h-5" /></span>
                  )}
                </div>
                <div className="flex-1 min-w-0">
                  <input
                    value={form.coverUrl}
                    onChange={e => setForm(prev => ({ ...prev, coverUrl: e.target.value }))}
                    placeholder={pickLang(language, { vi: 'Ảnh bìa album (URL hoặc chọn từ máy)', en: 'Album cover (URL or local image)', ja: 'アルバムカバー（URLまたは端末から）', zh: '专辑封面（URL 或本地图片）', ko: '앨범 커버 (URL 또는 기기 이미지)' })}
                    className={`w-full px-3 py-2 rounded-xl border outline-none text-xs ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                  />
                  <div className="mt-1.5 flex items-center gap-1.5 flex-wrap">
                    <button
                      type="button"
                      onClick={() => void handleFindArtwork()}
                      disabled={artworkLoading || (!form.album.trim() && !form.artist.trim())}
                      className={`px-3 py-1.5 rounded-lg text-[11px] font-medium flex items-center gap-1.5 cursor-pointer disabled:opacity-50 ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                    >
                      {artworkLoading ? <Loader2 className="w-3 h-3 animate-spin" /> : <ImageIcon className="w-3 h-3" />}
                      {pickLang(language, { vi: 'Tìm ảnh bìa', en: 'Find cover', ja: 'カバーを検索', zh: '查找封面', ko: '커버 찾기' })}
                    </button>
                    <label className={`px-3 py-1.5 rounded-lg text-[11px] font-medium flex items-center gap-1.5 cursor-pointer ${coverUploading ? 'opacity-50 pointer-events-none' : ''} ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}>
                      {coverUploading ? <Loader2 className="w-3 h-3 animate-spin" /> : <Upload className="w-3 h-3" />}
                      {pickLang(language, { vi: 'Chọn từ máy', en: 'Choose local', ja: '端末から選択', zh: '从本机选择', ko: '기기에서 선택' })}
                      <input
                        type="file"
                        accept="image/*"
                        className="hidden"
                        onChange={e => {
                          void handleLocalCover(e.target.files?.[0] || null);
                          e.currentTarget.value = '';
                        }}
                      />
                    </label>
                  </div>
                </div>
              </div>
            </div>

                          <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Giới thiệu album', en: 'Album description', ja: 'アルバム紹介', zh: '专辑介绍', ko: '앨범 소개' })}</span>
                <textarea
                  value={form.description}
                  onChange={e => setForm(prev => ({ ...prev, description: e.target.value }))}
                  rows={2}
                  placeholder={pickLang(language, { vi: 'Mô tả ngắn về album (hiển thị trong trang album)', en: 'Short album intro (shown on the album page)', ja: 'アルバムの短い紹介文', zh: '专辑简短介绍', ko: '앨범 소개 문구' })}
                  className={`w-full px-3 py-2 rounded-xl border outline-none text-xs resize-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#0a0a0a] border-white/10'}`}
                />
              </label>
<div className="mt-4 flex-1 min-h-0 overflow-y-auto no-scrollbar space-y-2.5 pr-1">
              {pendingTracks.map((track, index) => (
                <div key={track.id} className={`rounded-xl border p-3 ${isLight ? 'border-slate-200 bg-slate-50/60' : 'border-white/[0.07] bg-white/[0.025]'}`}>
                  <div className="flex items-center justify-between mb-2">
                    <span className="text-[11px] font-semibold">
                      {pickLang(language, { vi: 'Bài', en: 'Track', ja: '曲', zh: '歌曲', ko: '곡' })} {index + 1}
                    </span>
                    {pendingTracks.length > 1 && (
                      <button
                        type="button"
                        onClick={() => removeTrackDraft(track.id)}
                        className="w-6 h-6 rounded flex items-center justify-center text-zinc-400 hover:text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 cursor-pointer"
                      >
                        <X className="w-3 h-3" />
                      </button>
                    )}
                  </div>
                  <div className="grid grid-cols-2 gap-2.5">
                    <label className="text-xs">
                      <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tên bài *', en: 'Title *', ja: '曲名 *', zh: '歌曲名 *', ko: '곡명 *' })}</span>
                      <input value={track.title} onChange={e => updatePendingTrack(track.id, { title: e.target.value })} required className={`w-full px-3 py-1.5 rounded-lg border outline-none ${isLight ? 'bg-white border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                    </label>
                    <label className="text-xs">
                      <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Nghệ sĩ', en: 'Artist', ja: 'アーティスト', zh: '艺术家', ko: '아티스트' })}</span>
                      <input value={track.artist} onChange={e => updatePendingTrack(track.id, { artist: e.target.value })} placeholder={form.artist} className={`w-full px-3 py-1.5 rounded-lg border outline-none ${isLight ? 'bg-white border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                    </label>
                  </div>

                  <div className="mt-2 flex items-center gap-2.5">
                    <div className={`w-9 h-9 rounded-lg overflow-hidden border shrink-0 ${isLight ? 'bg-white border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                      {(track.coverUrl || form.coverUrl) ? (
                        <img src={track.coverUrl || form.coverUrl} alt="" className="w-full h-full object-cover" onError={e => handleImageError(e, track.title)} />
                      ) : (
                        <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><ImageIcon className="w-3.5 h-3.5" /></span>
                      )}
                    </div>
                    <div className="flex-1 min-w-0">
                      <input
                        value={track.coverUrl || ''}
                        onChange={e => updatePendingTrack(track.id, {
                          coverUrl: e.target.value.trim() || null,
                          coverManuallySet: Boolean(e.target.value.trim()),
                        })}
                        placeholder={pickLang(language, { vi: 'Bìa riêng — mặc định lấy từ file, không có mới dùng bìa album', en: 'Track cover — defaults to embedded art, then album', ja: '曲のカバー — 既定は埋め込み画像、なければアルバム', zh: '歌曲封面 — 默认用文件内嵌图，没有才用专辑封面', ko: '곡 커버 — 기본은 내장 이미지, 없으면 앨범 커버' })}
                        className={`w-full px-2.5 py-1.5 rounded-lg border outline-none text-[11px] ${isLight ? 'bg-white border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                      />
                    </div>
                    <label className={`px-2.5 py-1.5 rounded-lg border text-[10px] font-medium flex items-center gap-1.5 cursor-pointer ${pendingCoverUploadingId === track.id ? 'opacity-50 pointer-events-none' : ''} ${isLight ? 'border-slate-300 bg-white hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}>
                      {pendingCoverUploadingId === track.id ? <Loader2 className="w-3 h-3 animate-spin" /> : <ImageIcon className="w-3 h-3" />}
                      {pickLang(language, { vi: 'Bìa', en: 'Cover', ja: 'カバー', zh: '封面', ko: '커버' })}
                      <input
                        type="file"
                        accept="image/*"
                        className="hidden"
                        onChange={e => {
                          void handlePendingCoverFile(track.id, e.target.files?.[0] || null);
                          e.currentTarget.value = '';
                        }}
                      />
                    </label>
                  </div>

                  <div className="mt-2">
                    {isDesktopTauri ? (
                      <button
                        type="button"
                        onClick={() => void handlePickTrackFile(track.id)}
                        disabled={optimizingFile || uploading}
                        className={`w-full px-2 py-1.5 rounded-lg border text-[10px] font-medium flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-50 ${isLight ? 'border-slate-300 bg-white hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}
                      >
                        {optimizingFile ? <Loader2 className="w-3 h-3 animate-spin" /> : <Upload className="w-3 h-3" />}
                        {track.file ? track.file.name : pickLang(language, { vi: 'Chọn file', en: 'Choose file', ja: 'ファイル選択', zh: '选择文件', ko: '파일 선택' })}
                      </button>
                    ) : (
                      <input
                        type="file"
                        accept="audio/*,.mp3,.m4a,.flac,.wav,.ogg,.opus,.aac"
                        onChange={e => {
                          const file = e.target.files?.[0];
                          if (file) void applyTrackFile(track.id, file);
                          e.currentTarget.value = '';
                        }}
                        className={`w-full px-2 py-1.5 rounded-lg border text-[11px] ${isLight ? 'bg-white border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                      />
                    )}
                    <div className="mt-1.5 flex items-center gap-1.5">
                      {isDesktopTauri ? (
                        <button
                          type="button"
                          onClick={() => void handlePickTrackVideo(track.id)}
                          disabled={optimizingFile || uploading}
                          className={`flex-1 px-2 py-1.5 rounded-lg border text-[10px] font-medium flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-50 ${isLight ? 'border-slate-300 bg-white hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}
                        >
                          <Film className="w-3 h-3" />
                          {track.videoFile
                            ? track.videoFile.name
                            : pickLang(language, { vi: 'Thêm video (tuỳ chọn)', en: 'Add video (optional)', ja: '動画を追加（任意）', zh: '添加视频（可选）', ko: '비디오 추가 (선택)' })}
                        </button>
                      ) : (
                        <label className={`flex-1 px-2 py-1.5 rounded-lg border text-[10px] font-medium flex items-center justify-center gap-1.5 cursor-pointer ${isLight ? 'border-slate-300 bg-white hover:bg-slate-100' : 'border-white/[0.08] bg-white/[0.05] hover:bg-white/[0.09]'}`}>
                          <Film className="w-3 h-3" />
                          {track.videoFile
                            ? track.videoFile.name
                            : pickLang(language, { vi: 'Thêm video (tuỳ chọn)', en: 'Add video (optional)', ja: '動画を追加（任意）', zh: '添加视频（可选）', ko: '비디오 추가 (선택)' })}
                          <input
                            type="file"
                            accept="video/mp4,video/webm,.mp4,.webm"
                            className="hidden"
                            onChange={e => {
                              const file = e.target.files?.[0];
                              if (file) updatePendingTrack(track.id, { videoFile: file });
                              e.currentTarget.value = '';
                            }}
                          />
                        </label>
                      )}
                      {track.videoFile && (
                        <button
                          type="button"
                          onClick={() => updatePendingTrack(track.id, { videoFile: null })}
                          className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer shrink-0"
                        >
                          <X className="w-3 h-3" />
                        </button>
                      )}
                    </div>
                  </div>
                </div>
              ))}
            </div>

            <button
              type="button"
              onClick={addTrackDraft}
              className={`mt-3 w-full py-2 rounded-xl border text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer ${isLight ? 'border-slate-300 bg-slate-100 hover:bg-slate-200' : 'border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.08]'}`}
            >
              <Plus className="w-3.5 h-3.5" />
              {pickLang(language, { vi: 'Thêm bài', en: 'Add track', ja: '曲を追加', zh: '添加歌曲', ko: '곡 추가' })}
            </button>

            <div className="mt-4 flex items-center justify-end gap-2 shrink-0">
              <button type="button" onClick={() => setUploadOpen(false)} disabled={uploading} className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'}`}>
                {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
              </button>
              <button
                type="submit"
                disabled={uploading || readyTrackCount === 0}
                className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-2 cursor-pointer disabled:opacity-50"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                {uploading ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                {uploading
                  ? pickLang(language, { vi: 'Đang tải...', en: 'Uploading...', ja: 'アップロード中...', zh: '上传中...', ko: '업로드 중...' })
                  : `${pickLang(language, { vi: 'Tải', en: 'Upload', ja: 'アップロード', zh: '上传', ko: '업로드' })} ${readyTrackCount}`}
              </button>
            </div>
          </form>
        </div>
      )}

      {isAdmin && selectedArtist && (
        <div className="fixed inset-0 z-[145] flex items-center justify-center bg-black/80 backdrop-blur-md p-4" onClick={() => setSelectedArtist(null)}>
          <div
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-2xl rounded-2xl border shadow-2xl flex flex-col max-h-[90vh] ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-center justify-between gap-3 p-4 border-b border-white/[0.07]">
              <div className="flex items-center gap-3 min-w-0">
                <div className={`w-10 h-10 rounded-full overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                  {selectedArtist.avatar_url ? (
                    <img src={selectedArtist.avatar_url} alt={selectedArtist.stage_name} className="w-full h-full object-cover" onError={e => handleImageError(e, selectedArtist.stage_name)} />
                  ) : (
                    <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-5 h-5" /></span>
                  )}
                </div>
                <div className="min-w-0">
                  <p className="text-sm font-semibold truncate">{selectedArtist.stage_name}</p>
                  <p className={`text-[11px] truncate ${mutedCls}`}>{artistStatusLabel(selectedArtist.status, language)} · {selectedArtist.user_id}</p>
                </div>
              </div>
              <button type="button" onClick={() => setSelectedArtist(null)} className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-4 overflow-y-auto no-scrollbar space-y-4">
              <div className="flex items-center gap-2 flex-wrap">
                <button
                  type="button"
                  onClick={() => void handleReviewArtist(selectedArtist, 'changes_requested', { closeSelectedArtistAfter: true })}
                  className="px-3 py-1.5 rounded-lg text-[11px] font-semibold text-amber-300 border border-amber-500/30 bg-amber-500/10 hover:bg-amber-500/20 flex items-center gap-1.5 cursor-pointer"
                >
                  <MessageSquare className="w-3.5 h-3.5" />
                  {pickLang(language, { vi: 'Yêu cầu chỉnh sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })}
                </button>
                {selectedArtist.status !== 'approved' && (
                  <button
                    type="button"
                    onClick={() => void handleReviewArtist(selectedArtist, 'rejected', { closeSelectedArtistAfter: true })}
                    className="px-3 py-1.5 rounded-lg text-[11px] font-semibold text-red-300 border border-red-500/30 bg-red-500/10 hover:bg-red-500/20 flex items-center gap-1.5 cursor-pointer"
                  >
                    <X className="w-3.5 h-3.5" />
                    {pickLang(language, { vi: 'Từ chối', en: 'Reject', ja: '却下', zh: '拒绝', ko: '거절' })}
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => handleDeleteArtist(selectedArtist, { closeSelectedArtistAfter: true })}
                  className="px-3 py-1.5 rounded-lg text-[11px] font-semibold text-red-300 border border-red-500/30 bg-red-500/10 hover:bg-red-500/20 flex items-center gap-1.5 cursor-pointer"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                  {pickLang(language, { vi: 'Xóa hồ sơ', en: 'Delete profile', ja: 'プロフィール削除', zh: '删除资料', ko: '프로필 삭제' })}
                </button>
              </div>

              {selectedArtist.review_note && (
                <div className="rounded-xl border border-amber-500/25 bg-amber-500/10 px-3 py-2 text-[11px] text-amber-200">
                  {selectedArtist.review_note}
                </div>
              )}

              <div>
                <h3 className="text-xs font-semibold uppercase tracking-wider mb-2">
                  {pickLang(language, { vi: 'Album của nghệ sĩ', en: 'Artist albums', ja: 'アーティストのアルバム', zh: '艺术家专辑', ko: '아티스트 앨범' })} ({selectedArtistAlbums.length})
                </h3>
                {selectedArtistAlbums.length === 0 ? (
                  <p className={`text-xs ${mutedCls}`}>
                    {pickLang(language, { vi: 'Chưa có album.', en: 'No albums yet.', ja: 'アルバムはありません。', zh: '暂无专辑。', ko: '앨범이 없습니다.' })}
                  </p>
                ) : (
                  <div className="space-y-2">
                    {selectedArtistAlbums.map(album => {
                      const albumTracks = selectedArtistTracks.filter(track => track.album_id === album.id);
                      const expanded = expandedArtistAlbumId === album.id;
                      return (
                        <div key={album.id} className={`rounded-xl border overflow-hidden ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
                          <div className="flex items-center gap-2.5 px-3 py-2">
                            <button
                              type="button"
                              onClick={() => setExpandedArtistAlbumId(prev => prev === album.id ? null : album.id)}
                              className="flex items-center gap-2.5 min-w-0 flex-1 text-left cursor-pointer"
                            >
                              {expanded ? <ChevronDown className="w-3.5 h-3.5 shrink-0" /> : <ChevronRight className="w-3.5 h-3.5 shrink-0" />}
                              <div className={`w-9 h-9 rounded-lg overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                                {album.cover_url ? (
                                  <img src={album.cover_url} alt={album.title} className="w-full h-full object-cover" onError={e => handleImageError(e, album.id)} />
                                ) : (
                                  <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><Disc3 className="w-4 h-4" /></span>
                                )}
                              </div>
                              <div className="min-w-0">
                                <p className="text-xs font-semibold truncate">{album.title}</p>
                                <p className={`text-[10px] truncate ${mutedCls}`}>
                                  {albumTracks.length} {pickLang(language, { vi: 'bài', en: 'tracks', ja: '曲', zh: '首', ko: '곡' })}
                                </p>
                              </div>
                            </button>
                            <button
                              type="button"
                              onClick={() => void handleDeleteAlbum(album)}
                              className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer shrink-0"
                              title={pickLang(language, { vi: 'Xóa album', en: 'Delete album', ja: 'アルバム削除', zh: '删除专辑', ko: '앨범 삭제' })}
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          </div>
                          {expanded && (
                            <div className={`border-t ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
                              {albumTracks.length === 0 ? (
                                <p className={`px-3 py-2 text-[11px] ${mutedCls}`}>
                                  {pickLang(language, { vi: 'Album chưa có bài hát.', en: 'No tracks in this album.', ja: '曲がありません。', zh: '专辑暂无歌曲。', ko: '앨범에 곡이 없습니다.' })}
                                </p>
                              ) : albumTracks.map(track => (
                                <div key={track.id} className={`flex items-center gap-2 px-3 py-2 border-b last:border-b-0 ${isLight ? 'border-slate-100' : 'border-white/[0.04]'}`}>
                                  <div className="min-w-0 flex-1">
                                    <p className="text-[11px] font-semibold truncate">{track.title}</p>
                                    <p className={`text-[10px] truncate ${mutedCls}`}>{track.artist} · {artistStatusLabel(track.status, language)}</p>
                                  </div>
                                  {track.status !== 'published' && (
                                    <>
                                      <button
                                        type="button"
                                        onClick={() => void handleReviewTrack(track, 'published')}
                                        className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                                        title={pickLang(language, { vi: 'Duyệt phát hành', en: 'Approve & publish', ja: '承認して公開', zh: '通过并发布', ko: '승인 및 게시' })}
                                      >
                                        <Check className="w-3.5 h-3.5" />
                                      </button>
                                      <button
                                        type="button"
                                        onClick={() => void handleReviewTrack(track, 'changes_requested')}
                                        className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                                        title={pickLang(language, { vi: 'Yêu cầu chỉnh sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })}
                                      >
                                        <MessageSquare className="w-3.5 h-3.5" />
                                      </button>
                                      <button
                                        type="button"
                                        onClick={() => void handleReviewTrack(track, 'rejected')}
                                        className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                                        title={pickLang(language, { vi: 'Từ chối', en: 'Reject', ja: '却下', zh: '拒绝', ko: '거절' })}
                                      >
                                        <X className="w-3.5 h-3.5" />
                                      </button>
                                    </>
                                  )}
                                  <button
                                    type="button"
                                    onClick={() => {
                                      setSelectedArtist(null);
                                      openTrackEditor(track);
                                    }}
                                    className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                                    title={pickLang(language, { vi: 'Sửa bài', en: 'Edit track', ja: '曲を編集', zh: '编辑歌曲', ko: '곡 수정' })}
                                  >
                                    <Pencil className="w-3.5 h-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => void handleDeleteTrack(track)}
                                    className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                                    title={pickLang(language, { vi: 'Xóa bài', en: 'Delete track', ja: '曲を削除', zh: '删除歌曲', ko: '곡 삭제' })}
                                  >
                                    <Trash2 className="w-3.5 h-3.5" />
                                  </button>
                                </div>
                              ))}
                            </div>
                          )}
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>

              {selectedArtistAlbums.length === 0 && selectedArtistTracks.length > 0 && (
                <div>
                  <h3 className="text-xs font-semibold uppercase tracking-wider mb-2">
                    {pickLang(language, { vi: 'Bài hát', en: 'Tracks', ja: '曲', zh: '歌曲', ko: '곡' })} ({selectedArtistTracks.length})
                  </h3>
                  <div className="space-y-1">
                    {selectedArtistTracks.map(track => (
                      <div key={track.id} className={`flex items-center gap-2 px-3 py-2 rounded-lg ${isLight ? 'bg-slate-50' : 'bg-white/[0.03]'}`}>
                        <span className="text-[11px] flex-1 truncate">{track.title}</span>
                        <span className={`text-[10px] ${mutedCls}`}>{artistStatusLabel(track.status, language)}</span>
                        <button
                          type="button"
                          onClick={() => {
                            setSelectedArtist(null);
                            openTrackEditor(track);
                          }}
                          className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                        >
                          <Pencil className="w-3.5 h-3.5" />
                        </button>
                        <button
                          type="button"
                          onClick={() => void handleDeleteTrack(track)}
                          className="w-7 h-7 rounded-lg text-zinc-400 hover:text-[var(--accent-color)] hover:bg-white/5 flex items-center justify-center cursor-pointer"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      {ticketOpen && !isAdmin && (
        <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4" onClick={() => !ticketSending && setTicketOpen(false)}>
          <form
            onSubmit={handleSubmitReviewTicket}
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-lg rounded-2xl border p-5 shadow-2xl ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-center justify-between gap-3 mb-4">
              <div className="flex items-center gap-2.5">
                <span className="w-9 h-9 rounded-xl flex items-center justify-center" style={{ backgroundColor: `${accentColor}20`, color: accentColor }}>
                  <Send className="w-4 h-4" />
                </span>
                <div>
                  <h3 className="text-sm font-semibold">
                    {pickLang(language, { vi: 'Gửi yêu cầu kiểm duyệt', en: 'Send review request', ja: '審査リクエストを送信', zh: '发送审核请求', ko: '검토 요청 보내기' })}
                  </h3>
                  <p className={`text-[11px] ${mutedCls}`}>
                    {pickLang(language, { vi: 'Ticket sẽ được gửi tới admin kèm trạng thái hồ sơ/bài hiện tại.', en: 'A ticket is sent to the admin with your current profile/track status.', ja: '現在のプロフィール/曲の状態を添えて管理者に送信します。', zh: '工单会附带当前资料/歌曲状态发送给管理员。', ko: '현재 프로필/곡 상태와 함께 관리자에게 전송됩니다.' })}
                  </p>
                </div>
              </div>
              <button type="button" onClick={() => setTicketOpen(false)} disabled={ticketSending} className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="space-y-3">
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tiêu đề', en: 'Title', ja: '件名', zh: '标题', ko: '제목' })}</span>
                <input value={ticketTitle} onChange={e => setTicketTitle(e.target.value)} maxLength={120} required className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Nội dung', en: 'Description', ja: '内容', zh: '内容', ko: '내용' })}</span>
                <textarea value={ticketDescription} onChange={e => setTicketDescription(e.target.value)} rows={6} maxLength={3000} required className={`w-full px-3 py-2 rounded-xl border outline-none resize-y ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <p className={`text-[10px] ${mutedCls}`}>
                {pickLang(language, { vi: 'Email phản hồi: ', en: 'Reply email: ', ja: '返信先: ', zh: '回复邮箱：', ko: '회신 이메일: ' })}
                <span className="font-mono">{currentUser?.email || '—'}</span>
              </p>
            </div>

            <div className="mt-4 flex items-center justify-end gap-2">
              <button type="button" onClick={() => setTicketOpen(false)} disabled={ticketSending} className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'}`}>
                {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
              </button>
              <button type="submit" disabled={ticketSending || !currentUser?.email} className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer disabled:opacity-50" style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}>
                {ticketSending ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Send className="w-3.5 h-3.5" />}
                {ticketSending
                  ? pickLang(language, { vi: 'Đang gửi...', en: 'Sending...', ja: '送信中...', zh: '发送中...', ko: '전송 중...' })
                  : pickLang(language, { vi: 'Gửi ticket', en: 'Send ticket', ja: 'チケット送信', zh: '发送工单', ko: '티켓 보내기' })}
              </button>
            </div>
          </form>
        </div>
      )}

      {editingTrack && (
        <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4" onClick={() => setEditingTrack(null)}>
          <form
            onSubmit={handleSaveTrackEdit}
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-md rounded-2xl border p-5 shadow-2xl ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-center justify-between gap-3 mb-4">
              <div>
                <h3 className="text-sm font-semibold">
                  {pickLang(language, { vi: 'Chỉnh sửa bài hát', en: 'Edit track', ja: '曲を編集', zh: '编辑歌曲', ko: '곡 수정' })}
                </h3>
                <p className={`text-[11px] ${mutedCls}`}>
                  {isAdmin
                    ? pickLang(language, { vi: 'Admin cập nhật trực tiếp.', en: 'Admin updates apply directly.', ja: '管理者の変更は即時反映されます。', zh: '管理员修改直接生效。', ko: '관리자 수정은 즉시 적용됩니다.' })
                    : pickLang(language, { vi: 'Lưu xong bài sẽ quay lại trạng thái chờ duyệt.', en: 'Saving returns the track to pending review.', ja: '保存後は承認待ちに戻ります。', zh: '保存后将回到待审核状态。', ko: '저장 후 대기 상태로 돌아갑니다.' })}
                </p>
              </div>
              <button type="button" onClick={() => setEditingTrack(null)} className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>
            <div className="space-y-3">
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tên bài', en: 'Title', ja: '曲名', zh: '歌曲名', ko: '곡명' })}</span>
                <input value={editForm.title} onChange={e => setEditForm(prev => ({ ...prev, title: e.target.value }))} required className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Ca sĩ', en: 'Artist', ja: 'アーティスト', zh: '歌手', ko: '아티스트' })}</span>
                <input value={isAdmin ? editForm.artist : myArtist?.stage_name || editForm.artist} onChange={e => setEditForm(prev => ({ ...prev, artist: e.target.value }))} disabled={!isAdmin} className={`w-full px-3 py-2 rounded-xl border outline-none disabled:opacity-60 ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Album', en: 'Album', ja: 'アルバム', zh: '专辑', ko: '앨범' })}</span>
                <input value={editForm.album} onChange={e => setEditForm(prev => ({ ...prev, album: e.target.value }))} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="block text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'URL ảnh bìa', en: 'Cover URL', ja: 'カバーURL', zh: '封面 URL', ko: '커버 URL' })}</span>
                <input value={editForm.coverUrl} onChange={e => setEditForm(prev => ({ ...prev, coverUrl: e.target.value }))} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
                <span className={`mt-1.5 inline-flex px-3 py-1.5 rounded-lg text-[11px] font-medium items-center gap-1.5 cursor-pointer ${editCoverUploading ? 'opacity-50 pointer-events-none' : ''} ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}>
                  {editCoverUploading ? <Loader2 className="w-3 h-3 animate-spin" /> : <Upload className="w-3 h-3" />}
                  {pickLang(language, { vi: 'Chọn ảnh từ máy', en: 'Choose local image', ja: '端末から選択', zh: '从本机选择', ko: '기기에서 선택' })}
                  <input
                    type="file"
                    accept="image/*"
                    className="hidden"
                    onChange={e => {
                      void handleEditLocalCover(e.target.files?.[0] || null);
                      e.currentTarget.value = '';
                    }}
                  />
                </span>
              </label>
            </div>
            <div className="mt-4 flex items-center justify-end gap-2">
              <button type="button" onClick={() => setEditingTrack(null)} className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'}`}>
                {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
              </button>
              <button type="submit" disabled={!editForm.title.trim()} className="px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer disabled:opacity-50" style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}>
                {pickLang(language, { vi: 'Lưu', en: 'Save', ja: '保存', zh: '保存', ko: '저장' })}
              </button>
            </div>
          </form>
        </div>
      )}

      {reviewPrompt && (
        <div
          className="fixed inset-0 z-[160] flex items-center justify-center bg-black/75 backdrop-blur-md p-4"
          onClick={() => !reviewBusyId && setReviewPrompt(null)}
        >
          <form
            onSubmit={e => void handleConfirmReviewPrompt(e)}
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-md rounded-2xl border shadow-2xl overflow-hidden ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className={`flex items-center justify-between gap-3 px-5 py-4 border-b ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <div className="flex items-center gap-2.5 min-w-0">
                <span className={`w-9 h-9 rounded-xl flex items-center justify-center shrink-0 border ${
                  reviewPrompt.decision === 'changes_requested'
                    ? 'bg-amber-500/15 border-amber-500/30 text-amber-400'
                    : 'bg-red-500/15 border-red-500/30 text-red-400'
                }`}>
                  {reviewPrompt.decision === 'changes_requested' ? <MessageSquare className="w-4 h-4" /> : <X className="w-4 h-4" />}
                </span>
                <div className="min-w-0">
                  <h3 className="text-sm font-semibold truncate">
                    {reviewPrompt.decision === 'changes_requested'
                      ? pickLang(language, { vi: 'Yêu cầu chỉnh sửa', en: 'Request changes', ja: '修正依頼', zh: '要求修改', ko: '수정 요청' })
                      : reviewPrompt.kind === 'artist'
                      ? pickLang(language, { vi: 'Từ chối hồ sơ Artist', en: 'Reject artist profile', ja: 'プロフィールを却下', zh: '拒绝艺术家资料', ko: '아티스트 프로필 거절' })
                      : pickLang(language, { vi: 'Từ chối bài hát', en: 'Reject track', ja: '曲を却下', zh: '拒绝歌曲', ko: '곡 거절' })}
                  </h3>
                  <p className={`text-[11px] truncate ${mutedCls}`}>
                    {pickLang(language, {
                      vi: 'Nội dung này sẽ hiển thị trực tiếp cho nghệ sĩ.',
                      en: 'This note will be visible to the artist.',
                      ja: 'このメモはアーティストに表示されます。',
                      zh: '此备注将显示给艺术家。',
                      ko: 'ì´ ë©”ëª¨ëŠ” ì•„í‹°ìŠ¤íŠ¸ì—ê²Œ í‘œì‹œë©ë‹ˆë‹¤.',
                    })}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setReviewPrompt(null)}
                disabled={Boolean(reviewBusyId)}
                className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer shrink-0"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-5 space-y-3.5">
              <div className={`flex items-center gap-2.5 px-3 py-2 rounded-xl border ${isLight ? 'border-slate-200 bg-slate-50' : 'border-white/[0.07] bg-white/[0.03]'}`}>
                <div className={`w-8 h-8 rounded-lg overflow-hidden shrink-0 border ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                  {reviewPrompt.kind === 'artist' ? (
                    reviewPrompt.artist.avatar_url ? (
                      <img src={reviewPrompt.artist.avatar_url} alt="" className="w-full h-full object-cover" onError={e => handleImageError(e, reviewPrompt.artist.stage_name)} />
                    ) : (
                      <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><UserRound className="w-4 h-4" /></span>
                    )
                  ) : reviewPrompt.track.cover_url ? (
                    <img src={reviewPrompt.track.cover_url} alt="" className="w-full h-full object-cover" onError={e => handleImageError(e, reviewPrompt.track.id)} />
                  ) : (
                    <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><Disc3 className="w-4 h-4" /></span>
                  )}
                </div>
                <div className="min-w-0">
                  <p className="text-xs font-semibold truncate">
                    {reviewPrompt.kind === 'artist' ? reviewPrompt.artist.stage_name : reviewPrompt.track.title}
                  </p>
                  <p className={`text-[10px] truncate ${mutedCls}`}>
                    {reviewPrompt.kind === 'artist'
                      ? reviewPrompt.artist.user_id
                      : `${reviewPrompt.track.artist} · ${reviewPrompt.track.album || 'Singles'}`}
                  </p>
                </div>
              </div>

              <div className="flex flex-wrap gap-1.5">
                {(reviewPrompt.kind === 'artist'
                  ? [
                      pickLang(language, { vi: 'Cập nhật ảnh đại diện rõ hơn', en: 'Use a clearer avatar image', ja: 'より鮮明なアバターに変更してください', zh: '请更换更清晰的头像', ko: '더 선명한 아바타를 사용해 주세요' }),
                      pickLang(language, { vi: 'Bổ sung phần giới thiệu', en: 'Add a short artist bio', ja: '自己紹介を追加してください', zh: '请补充艺术家简介', ko: '아티스트 소개를 추가해 주세요' }),
                      pickLang(language, { vi: 'Tên nghệ sĩ chưa phù hợp', en: 'Stage name needs adjustment', ja: 'アーティスト名を調整してください', zh: '艺名需要调整', ko: '활동명을 수정해 주세요' }),
                    ]
                  : [
                      pickLang(language, { vi: 'Cháº¥t lÆ°á»£ng Ã¢m thanh chÆ°a Ä‘áº¡t', en: 'Audio quality needs improvement', ja: 'éŸ³è³ªã®æ”¹å–„ãŒå¿…è¦ã§ã™', zh: 'éŸ³è´¨æœªè¾¾è¦æ±‚', ko: 'ìŒì§ˆ ê°œì„ ì´ í•„ìš”í•©ë‹ˆë‹¤' }),
                      pickLang(language, { vi: 'Cần cập nhật ảnh bìa', en: 'Please update the cover art', ja: 'カバー画像を更新してください', zh: '请更新专辑封面', ko: '커버 이미지를 업데이트해 주세요' }),
                      pickLang(language, { vi: 'Thông tin bài hát chưa chính xác', en: 'Track metadata needs correction', ja: '曲情報を修正してください', zh: '歌曲信息不准确', ko: '곡 정보를 수정해 주세요' }),
                    ]
                ).map(chip => (
                  <button
                    key={chip}
                    type="button"
                    onClick={() => setReviewNoteInput(chip)}
                    className={`px-2.5 py-1 rounded-lg text-[10px] font-medium border transition-colors cursor-pointer ${isLight ? 'border-slate-200 bg-slate-50 hover:bg-slate-100 text-slate-600' : 'border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.08] text-zinc-300'}`}
                  >
                    {chip}
                  </button>
                ))}
              </div>

              <label className="block text-xs">
                <div className="flex items-center justify-between mb-1.5">
                  <span className={`font-medium ${mutedCls}`}>
                    {pickLang(language, {
                      vi: 'Lý do / nội dung cần chỉnh sửa *',
                      en: 'Reason / requested changes *',
                      ja: '理由・修正内容 *',
                      zh: '原因 / 修改建议 *',
                      ko: 'ì‚¬ìœ  / ìˆ˜ì • ìš”ì²­ ë‚´ìš© *',
                    })}
                  </span>
                  <span className={`text-[10px] font-mono ${mutedCls}`}>{reviewNoteInput.length}/500</span>
                </div>
                <textarea
                  autoFocus
                  value={reviewNoteInput}
                  onChange={e => setReviewNoteInput(e.target.value)}
                  onKeyDown={e => {
                    if (e.key === 'Escape' && !reviewBusyId) {
                      setReviewPrompt(null);
                    } else if (e.key === 'Enter' && (e.ctrlKey || e.metaKey) && reviewNoteInput.trim()) {
                      e.preventDefault();
                      void handleConfirmReviewPrompt();
                    }
                  }}
                  rows={3}
                  maxLength={500}
                  required
                  placeholder={pickLang(language, {
                    vi: 'Nhập lý do hoặc hướng dẫn cụ thể để nghệ sĩ chỉnh sửa...',
                    en: 'Enter a clear reason or instructions for the artist...',
                    ja: '理由や修正内容を入力してください...',
                    zh: '请输入原因或具体修改说明...',
                    ko: 'ì•„í‹°ìŠ¤íŠ¸ê°€ ìˆ˜ì •í•  ìˆ˜ ìžˆë„ë¡ êµ¬ì²´ì ì¸ ì‚¬ìœ ë¥¼ ìž…ë ¥í•˜ì„¸ìš”...',
                  })}
                  className={`w-full px-3 py-2.5 rounded-xl border outline-none resize-none text-xs leading-relaxed ${isLight ? 'bg-slate-50 border-slate-300 focus:border-slate-500' : 'bg-[#09090c] border-white/[0.08] focus:border-white/25'}`}
                />
              </label>

              <div className="flex items-center justify-end gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => setReviewPrompt(null)}
                  disabled={Boolean(reviewBusyId)}
                  className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer disabled:opacity-50 ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                >
                  {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
                </button>
                <button
                  type="submit"
                  disabled={!reviewNoteInput.trim() || Boolean(reviewBusyId)}
                  className={`px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer disabled:opacity-50 ${
                    reviewPrompt.decision === 'changes_requested'
                      ? 'bg-amber-500 hover:bg-amber-400 text-black'
                      : 'bg-red-500 hover:bg-red-400 text-white'
                  }`}
                >
                  {reviewBusyId ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : reviewPrompt.decision === 'changes_requested' ? <MessageSquare className="w-3.5 h-3.5" /> : <X className="w-3.5 h-3.5" />}
                  {reviewPrompt.decision === 'changes_requested'
                    ? pickLang(language, { vi: 'Gửi yêu cầu sửa', en: 'Send request', ja: '修正を依頼', zh: '发送修改请求', ko: '수정 요청 보내기' })
                    : pickLang(language, { vi: 'Xác nhận từ chối', en: 'Confirm reject', ja: '却下を確定', zh: '确认拒绝', ko: '거절 확인' })}
                </button>
              </div>
            </div>
          </form>
        </div>
      )}

      {confirmAction && (
        <div
          className="fixed inset-0 z-[165] flex items-center justify-center bg-black/75 backdrop-blur-md p-4"
          onClick={() => !confirmBusy && setConfirmAction(null)}
        >
          <div
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-sm rounded-2xl border p-5 shadow-2xl space-y-4 ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e0e] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-start gap-3">
              <span className="w-9 h-9 rounded-xl flex items-center justify-center shrink-0 bg-red-500/15 border border-red-500/30 text-red-400">
                <Trash2 className="w-4 h-4" />
              </span>
              <div className="min-w-0">
                <h3 className="text-sm font-semibold">{confirmAction.title}</h3>
                <p className={`text-xs mt-1 leading-relaxed ${mutedCls}`}>{confirmAction.message}</p>
              </div>
            </div>
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => setConfirmAction(null)}
                disabled={confirmBusy}
                className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer disabled:opacity-50 ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
              >
                {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
              </button>
              <button
                type="button"
                disabled={confirmBusy}
                onClick={async () => {
                  setConfirmBusy(true);
                  try {
                    await confirmAction.onConfirm();
                    setConfirmAction(null);
                  } finally {
                    setConfirmBusy(false);
                  }
                }}
                className="px-4 py-2 rounded-xl text-xs font-semibold bg-red-500 hover:bg-red-400 text-white flex items-center gap-1.5 cursor-pointer disabled:opacity-50"
              >
                {confirmBusy ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Trash2 className="w-3.5 h-3.5" />}
                {confirmAction.confirmLabel}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
