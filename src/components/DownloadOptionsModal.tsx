import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Check,
  Download,
  Film,
  Headphones,
  Info,
  Music,
  Search,
  X,
} from 'lucide-react';
import { Track, UserAlbum } from '../types';
import { LanguageCode, pickLang } from '../locales/i18n';
import {
  deduplicateTracks,
  getContrastTextColor,
  handleImageError,
  optimizeThumbnailUrl,
  sanitizeTrackTitle,
} from '../utils/trackUtils';
import {
  DOWNLOAD_VIDEO_QUALITY_OPTIONS,
  DownloadFormatMode,
  DownloadVideoQuality,
  canTrackDownloadVideo,
  getDefaultAlbumChecklistIds,
  getTrackLocalDownloadState,
  loadSavedDownloadFormatMode,
  loadSavedDownloadVideoQuality,
  saveDownloadFormatMode,
  saveDownloadVideoQuality,
} from '../utils/downloadOptions';

export type PendingDownloadTarget =
  | { kind: 'track'; track: Track; defaultMode?: DownloadFormatMode }
  | { kind: 'album'; album: UserAlbum; tracks: Track[] };

interface DownloadOptionsModalProps {
  target: PendingDownloadTarget | null;
  localTracks: Track[];
  onClose: () => void;
  onConfirmTrack: (track: Track, mode: DownloadFormatMode, quality: DownloadVideoQuality) => void;
  onConfirmAlbum: (
    album: UserAlbum,
    selectedTracks: Track[],
    mode: DownloadFormatMode,
    quality: DownloadVideoQuality
  ) => void;
  language?: LanguageCode;
  accentColor?: string;
}

const formatDuration = (secs: number): string => {
  if (!secs || secs <= 0) return '';
  const m = Math.floor(secs / 60);
  const s = Math.floor(secs % 60);
  return `${m}:${s < 10 ? '0' : ''}${s}`;
};

export const DownloadOptionsModal: React.FC<DownloadOptionsModalProps> = ({
  target,
  localTracks,
  onClose,
  onConfirmTrack,
  onConfirmAlbum,
  language = 'vi',
  accentColor = '#ff2a55',
}) => {
  const [mode, setMode] = useState<DownloadFormatMode>('audio');
  const [quality, setQuality] = useState<DownloadVideoQuality>(() => loadSavedDownloadVideoQuality());
  const [selectedIds, setSelectedIds] = useState<Set<string>>(() => new Set());
  const [searchQuery, setSearchQuery] = useState('');
  const hasManualSelectionRef = useRef(false);

  const albumTracks = useMemo(() => {
    if (!target || target.kind !== 'album') return [];
    return deduplicateTracks(target.tracks || []);
  }, [target]);

  const supportsVideoForTarget = useMemo(() => {
    if (!target) return false;
    if (target.kind === 'track') return canTrackDownloadVideo(target.track);
    return albumTracks.some((t) => canTrackDownloadVideo(t));
  }, [target, albumTracks]);

  const hasNonYoutubeInAlbum = useMemo(() => {
    if (!target || target.kind !== 'album') return false;
    return albumTracks.some((t) => t.source !== 'local' && !canTrackDownloadVideo(t));
  }, [target, albumTracks]);

  useEffect(() => {
    if (!target) return;
    hasManualSelectionRef.current = false;
    setSearchQuery('');

    const preferred = loadSavedDownloadFormatMode();
    const initialMode: DownloadFormatMode =
      target.kind === 'track'
        ? canTrackDownloadVideo(target.track)
          ? target.defaultMode || preferred
          : 'audio'
        : albumTracks.some((t) => canTrackDownloadVideo(t))
        ? preferred
        : 'audio';

    setMode(initialMode);
    setQuality(loadSavedDownloadVideoQuality());

    if (target.kind === 'album') {
      setSelectedIds(new Set(getDefaultAlbumChecklistIds(albumTracks, localTracks, initialMode)));
    } else {
      setSelectedIds(new Set());
    }
  }, [target]);

  useEffect(() => {
    if (!target) return;
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        onClose();
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [target, onClose]);

  const handleSelectMode = (nextMode: DownloadFormatMode) => {
    if (nextMode === 'video' && !supportsVideoForTarget) return;
    setMode(nextMode);
    if (target?.kind === 'album' && !hasManualSelectionRef.current) {
      setSelectedIds(new Set(getDefaultAlbumChecklistIds(albumTracks, localTracks, nextMode)));
    }
  };

  const trackState = useMemo(() => {
    if (!target || target.kind !== 'track') return null;
    return getTrackLocalDownloadState(target.track, localTracks);
  }, [target, localTracks]);

  const albumRowStates = useMemo(() => {
    const map = new Map<string, ReturnType<typeof getTrackLocalDownloadState>>();
    for (const t of albumTracks) {
      map.set(t.id, getTrackLocalDownloadState(t, localTracks));
    }
    return map;
  }, [albumTracks, localTracks]);

  const downloadableAlbumTracks = useMemo(
    () => albumTracks.filter((t) => t.source !== 'local'),
    [albumTracks]
  );

  const filteredAlbumTracks = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return albumTracks;
    return albumTracks.filter(
      (t) =>
        (t.title || '').toLowerCase().includes(q) ||
        (t.artist || '').toLowerCase().includes(q)
    );
  }, [albumTracks, searchQuery]);

  if (!target) return null;

  const isAlbum = target.kind === 'album';

  const handleToggleTrack = (track: Track) => {
    if (track.source === 'local') return;
    hasManualSelectionRef.current = true;
    setSelectedIds((prev) => {
      const next = new Set(prev);
      if (next.has(track.id)) {
        next.delete(track.id);
      } else {
        next.add(track.id);
      }
      return next;
    });
  };

  const handleSelectMissing = () => {
    hasManualSelectionRef.current = false;
    setSelectedIds(new Set(getDefaultAlbumChecklistIds(albumTracks, localTracks, mode)));
  };

  const handleSelectAll = () => {
    hasManualSelectionRef.current = true;
    setSelectedIds(new Set(downloadableAlbumTracks.map((t) => t.id)));
  };

  const handleDeselectAll = () => {
    hasManualSelectionRef.current = true;
    setSelectedIds(new Set());
  };

  const handleConfirm = () => {
    const effectiveMode: DownloadFormatMode = supportsVideoForTarget ? mode : 'audio';
    const effectiveQuality: DownloadVideoQuality = effectiveMode === 'video' ? quality : 'auto';
    if (supportsVideoForTarget) {
      saveDownloadFormatMode(effectiveMode);
    }
    if (effectiveMode === 'video') {
      saveDownloadVideoQuality(effectiveQuality);
    }

    if (target.kind === 'track') {
      onConfirmTrack(target.track, effectiveMode, effectiveQuality);
      return;
    }

    const chosen = albumTracks.filter((t) => t.source !== 'local' && selectedIds.has(t.id));
    if (chosen.length === 0) return;
    onConfirmAlbum(target.album, chosen, effectiveMode, effectiveQuality);
  };

  const confirmDisabled = isAlbum && selectedIds.size === 0;
  const ctaTextColor = getContrastTextColor(accentColor);

  return (
    <div
      className="fixed inset-0 bg-black/80 backdrop-blur-md z-[9999] flex items-center justify-center p-3 sm:p-5 select-none animate-in fade-in duration-150"
      onClick={onClose}
    >
      <div
        className={`w-full ${
          isAlbum ? 'max-w-xl' : 'max-w-md'
        } bg-[#0e0e0e] border border-white/[0.08] rounded-2xl shadow-[0_24px_64px_rgba(0,0,0,0.85)] flex flex-col max-h-[90vh] overflow-hidden text-white`}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="flex items-center justify-between px-5 py-4 border-b border-white/[0.07] shrink-0">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-9 h-9 rounded-xl flex items-center justify-center border border-white/[0.08] bg-white/[0.05] text-zinc-200 shrink-0">
              <Download className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <h3 className="text-[15px] font-semibold text-white tracking-tight truncate">
                {isAlbum
                  ? pickLang(language, {
                      vi: 'Tùy chọn tải xuống Album',
                      en: 'Album Download Options',
                      ja: 'アルバムのダウンロード設定',
                      zh: '专辑下载选项',
                      ko: '앨범 다운로드 옵션',
                    })
                  : pickLang(language, {
                      vi: 'Chọn định dạng tải xuống',
                      en: 'Choose Download Format',
                      ja: 'ダウンロード形式を選択',
                      zh: '选择下载格式',
                      ko: '다운로드 형식 선택',
                    })}
              </h3>
              <p className="text-xs text-zinc-400 mt-0.5 truncate">
                {isAlbum
                  ? target.album.title
                  : `${sanitizeTrackTitle(target.track.title)} • ${target.track.artist}`}
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer shrink-0"
            aria-label={pickLang(language, { vi: 'Đóng', en: 'Close', ja: '閉じる', zh: '关闭', ko: '닫기' })}
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Body */}
        <div className="p-5 space-y-4 overflow-y-auto overscroll-contain flex-1 no-scrollbar">
          {/* Format Mode Selector */}
          <div className="space-y-2">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-zinc-200">
                {pickLang(language, {
                  vi: 'Định dạng tải về máy',
                  en: 'Download Format',
                  ja: '保存形式',
                  zh: '下载类型',
                  ko: '저장 형식',
                })}
              </span>
              {!isAlbum && trackState?.hasLocalAudio && (
                <span
                  className={`text-[10px] font-medium px-2 py-0.5 rounded-md border ${
                    trackState.hasLocalVideo
                      ? 'bg-emerald-500/15 text-emerald-300 border-emerald-500/30'
                      : 'bg-cyan-500/15 text-cyan-300 border-cyan-500/30'
                  }`}
                >
                  {trackState.hasLocalVideo
                    ? pickLang(language, {
                        vi: 'Đã có Video MP4',
                        en: 'MP4 Video Saved',
                        ja: 'MP4動画あり',
                        zh: '已保存 MP4 视频',
                        ko: 'MP4 비디오 저장됨',
                      })
                    : pickLang(language, {
                        vi: 'Đã tải bản nhạc',
                        en: 'Audio Saved',
                        ja: '音声保存済み',
                        zh: '已保存音频',
                        ko: '오디오 저장됨',
                      })}
                </span>
              )}
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
              {/* Audio Only Option */}              <button
                type="button"
                onClick={() => handleSelectMode('audio')}
                className={`text-left p-3.5 rounded-xl border transition-all cursor-pointer relative ${
                  mode === 'audio'
                    ? 'bg-white/[0.07] border-white/30 shadow-lg'
                    : 'bg-[#09090c] border-white/[0.08] hover:border-white/20 hover:bg-white/[0.03]'
                }`}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <div
                      className={`w-8 h-8 rounded-lg flex items-center justify-center shrink-0 border ${
                        mode === 'audio'
                          ? 'bg-white/15 border-white/25 text-white'
                          : 'bg-white/[0.04] border-white/[0.08] text-zinc-400'
                      }`}
                    >
                      <Headphones className="w-4 h-4" />
                    </div>
                    <div className="min-w-0">
                      <div className="text-xs font-semibold text-white truncate">
                        {pickLang(language, {
                          vi: 'Chỉ tải nhạc',
                          en: 'Audio Only',
                          ja: '音声のみ',
                          zh: '仅下载音乐',
                          ko: '오디오만 다운로드',
                        })}
                      </div>
                      <div className="text-[10px] font-mono text-zinc-400 mt-0.5">.m4a / .mp3</div>
                    </div>
                  </div>
                  <span
                    className={`w-4 h-4 rounded-full border flex items-center justify-center shrink-0 mt-0.5 ${
                      mode === 'audio'
                        ? 'border-transparent text-black'
                        : 'border-white/25 bg-transparent'
                    }`}
                    style={mode === 'audio' ? { backgroundColor: accentColor } : undefined}
                  >
                    {mode === 'audio' && <Check className="w-2.5 h-2.5 stroke-[3]" style={{ color: ctaTextColor }} />}
                  </span>
                </div>
                <p className="text-[11px] text-zinc-400 mt-2 leading-relaxed">
                  {pickLang(language, {
                    vi: 'Dung lượng nhẹ, tải nhanh, nghe nền & Equalizer mượt mà.',
                    en: 'Lightweight, fast download, ideal for background listening & EQ.',
                    ja: '軽量で高速、バックグラウンド再生やEQに最適です。',
                    zh: '体积小、下载快，适合后台播放与均衡器调节。',
                    ko: '가볍고 빠른 다운로드로 백그라운드 재생 및 EQ에 적합합니다.',
                  })}
                </p>
              </button>

              {/* Video MP4 Option */}
              <button
                type="button"
                disabled={!supportsVideoForTarget}
                onClick={() => handleSelectMode('video')}
                className={`text-left p-3.5 rounded-xl border transition-all relative ${
                  !supportsVideoForTarget
                    ? 'bg-[#08080b] border-white/[0.05] opacity-45 cursor-not-allowed'
                    : mode === 'video'
                    ? 'bg-emerald-500/[0.08] border-emerald-400/50 shadow-lg cursor-pointer'
                    : 'bg-[#09090c] border-white/[0.08] hover:border-white/20 hover:bg-white/[0.03] cursor-pointer'
                }`}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <div
                      className={`w-8 h-8 rounded-lg flex items-center justify-center shrink-0 border ${
                        mode === 'video' && supportsVideoForTarget
                          ? 'bg-emerald-500/20 border-emerald-400/40 text-emerald-300'
                          : 'bg-white/[0.04] border-white/[0.08] text-zinc-400'
                      }`}
                    >
                      <Film className="w-4 h-4" />
                    </div>
                    <div className="min-w-0">
                      <div className="text-xs font-semibold text-white truncate flex items-center gap-1.5">
                        <span className="truncate">
                          {pickLang(language, {
                            vi: 'Tải kèm Video (MP4)',
                            en: 'Video (MP4)',
                            ja: '動画付き (MP4)',
                            zh: '下载视频 (MP4)',
                            ko: '비디오 포함 (MP4)',
                          })}
                        </span>
                      </div>
                      <div className="text-[10px] font-mono text-emerald-400/90 mt-0.5">.mp4 • LOSSLESS</div>
                    </div>
                  </div>
                  <span
                    className={`w-4 h-4 rounded-full border flex items-center justify-center shrink-0 mt-0.5 ${
                      mode === 'video' && supportsVideoForTarget
                        ? 'border-emerald-400 bg-emerald-400 text-black'
                        : 'border-white/25 bg-transparent'
                    }`}
                  >
                    {mode === 'video' && supportsVideoForTarget && (
                      <Check className="w-2.5 h-2.5 stroke-[3] text-black" />
                    )}
                  </span>
                </div>
                <p className="text-[11px] text-zinc-400 mt-2 leading-relaxed">
                  {supportsVideoForTarget
                    ? pickLang(language, {
                        vi: 'Lưu video MP4 xem offline trong khung phát nổi kèm mác LOSSLESS.',
                        en: 'Save MP4 video for offline floating window playback with LOSSLESS badge.',
                        ja: 'MP4動画を保存し、LOSSLESSバッジ付きフローティング枠でオフライン再生。',
                        zh: '保存 MP4 视频，离线在悬浮窗以 LOSSLESS 标识播放。',
                        ko: 'MP4 비디오를 저장해 오프라인 플로팅 창에서 LOSSLESS 배지로 재생합니다.',
                      })
                    : pickLang(language, {
                        vi: 'SoundCloud / Audius chỉ hỗ trợ tải âm thanh.',
                        en: 'SoundCloud / Audius only support audio downloads.',
                        ja: 'SoundCloud / Audius は音声ダウンロードのみ対応しています。',
                        zh: 'SoundCloud / Audius 仅支持音频下载。',
                        ko: 'SoundCloud / Audius는 오디오 다운로드만 지원합니다.',
                      })}
                </p>
              </button>
            </div>

            {/* MP4 resolution picker */}
            {mode === 'video' && supportsVideoForTarget && (
              <div className="space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-xs font-semibold text-zinc-200">
                    {pickLang(language, {
                      vi: 'Độ phân giải MP4',
                      en: 'MP4 Resolution',
                      ja: 'MP4 解像度',
                      zh: 'MP4 分辨率',
                      ko: 'MP4 해상도',
                    })}
                  </span>
                  <span className="text-[10px] font-mono text-zinc-500">
                    {isAlbum
                      ? pickLang(language, {
                          vi: 'Áp dụng cho mọi video YouTube',
                          en: 'Applies to every YouTube video',
                          ja: 'すべてのYouTube動画に適用',
                          zh: '应用于所有 YouTube 视频',
                          ko: '모든 YouTube 비디오에 적용',
                        })
                      : quality === 'auto'
                      ? pickLang(language, {
                          vi: 'Tự động (cao nhất ≤ 2160p)',
                          en: 'Auto (best ≤ 2160p)',
                          ja: '自動（最高 ≤ 2160p）',
                          zh: '自动（最高 ≤ 2160p）',
                          ko: '자동 (최고 ≤ 2160p)',
                        })
                      : `${quality}p`}
                  </span>
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {DOWNLOAD_VIDEO_QUALITY_OPTIONS.map(option => {
                    const active = quality === option.value;
                    return (
                      <button
                        key={option.value}
                        type="button"
                        onClick={() => setQuality(option.value)}
                        className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border transition-colors cursor-pointer ${
                          active
                            ? 'bg-emerald-500/15 border-emerald-400/50 text-emerald-200'
                            : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:bg-white/[0.09] hover:text-white'
                        }`}
                      >
                        {option.value === 'auto'
                          ? pickLang(language, {
                              vi: 'Tự động',
                              en: 'Auto',
                              ja: '自動',
                              zh: '自动',
                              ko: '자동',
                            })
                          : `${option.value}p`}
                      </button>
                    );
                  })}
                </div>
                {!isAlbum && trackState?.hasLocalVideo && (
                  <p className="flex items-start gap-1.5 text-[11px] text-amber-300/90 leading-relaxed">
                    <Info className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                    <span>
                      {pickLang(language, {
                        vi: 'Video MP4 đã có sẵn — tải lại để chọn độ phân giải khác (file cũ sẽ được thay thế).',
                        en: 'MP4 already saved — download again to switch resolution (the old file will be replaced).',
                        ja: 'MP4は保存済みです。再度ダウンロードして解像度を変更できます（旧ファイルは置き換わります）。',
                        zh: '已保存 MP4 — 可重新下载以更换分辨率（旧文件将被替换）。',
                        ko: 'MP4가 이미 저장되어 있습니다. 다시 다운로드해 해상도를 변경할 수 있습니다 (이전 파일은 대체됩니다).',
                      })}
                    </span>
                  </p>
                )}
              </div>
            )}

            {isAlbum && mode === 'video' && hasNonYoutubeInAlbum && (
              <div className="flex items-center gap-2 px-3 py-2 rounded-xl bg-white/[0.04] border border-white/[0.07] text-[11px] text-zinc-300">
                <Info className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
                <span>
                  {pickLang(language, {
                    vi: 'Bài hát từ YouTube sẽ tải Video MP4; các bài SoundCloud/Audius trong album sẽ tự động tải bản âm thanh.',
                    en: 'YouTube tracks will download as MP4 video; SoundCloud/Audius tracks will download as audio automatically.',
                    ja: 'YouTube曲はMP4動画として、SoundCloud/Audius曲は自動的に音声としてダウンロードされます。',
                    zh: 'YouTube 曲目将下载为 MP4 视频；SoundCloud/Audius 曲目将自动下载音频。',
                    ko: 'YouTube 트랙은 MP4 비디오로, SoundCloud/Audius 트랙은 자동으로 오디오로 다운로드됩니다.',
                  })}
                </span>
              </div>
            )}
          </div>

          {/* Album Checklist Section */}
          {isAlbum && (
            <div className="pt-1 space-y-2.5">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <span className="text-xs font-semibold text-white flex items-center gap-1.5">
                    <Music className="w-3.5 h-3.5 text-zinc-400" />
                    <span>
                      {pickLang(language, {
                        vi: 'Chọn bài hát cần tải xuống',
                        en: 'Select Tracks to Download',
                        ja: 'ダウンロードする曲を選択',
                        zh: '选择要下载的歌曲',
                        ko: '다운로드할 트랙 선택',
                      })}
                    </span>
                  </span>
                  <span className="text-[11px] font-medium px-2 py-0.5 rounded-md bg-white/[0.07] text-zinc-300 tabular-nums">
                    {selectedIds.size}/{downloadableAlbumTracks.length}
                  </span>
                </div>

                <div className="flex items-center gap-1.5 flex-wrap">
                  <button
                    type="button"
                    onClick={handleSelectMissing}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-200 hover:text-white transition-colors cursor-pointer"
                  >
                    {pickLang(language, {
                      vi: 'Chưa tải',
                      en: 'Missing',
                      ja: '未保存のみ',
                      zh: '未下载',
                      ko: '미저장만',
                    })}
                  </button>
                  <button
                    type="button"
                    onClick={handleSelectAll}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-300 hover:text-white transition-colors cursor-pointer"
                  >
                    {pickLang(language, {
                      vi: 'Tất cả',
                      en: 'All',
                      ja: 'すべて',
                      zh: '全选',
                      ko: '전체',
                    })}
                  </button>
                  <button
                    type="button"
                    onClick={handleDeselectAll}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-medium border border-white/[0.08] bg-white/[0.04] hover:bg-white/[0.09] text-zinc-400 hover:text-white transition-colors cursor-pointer"
                  >
                    {pickLang(language, {
                      vi: 'Bỏ chọn',
                      en: 'Clear',
                      ja: '解除',
                      zh: '清空',
                      ko: '해제',
                    })}
                  </button>
                </div>
              </div>

              {albumTracks.length > 6 && (
                <div className="relative">
                  <Search className="w-3.5 h-3.5 text-zinc-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input
                    type="text"
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    placeholder={pickLang(language, {
                      vi: 'Tìm nhanh bài hát hoặc nghệ sĩ trong album...',
                      en: 'Filter songs or artists in this album...',
                      ja: 'アルバム内の曲やアーティストを絞り込み...',
                      zh: '搜索专辑内的歌曲或歌手...',
                      ko: '앨범 내 곡 또는 아티스트 검색...',
                    })}
                    className="w-full pl-8 pr-3 py-2 bg-[#09090c] border border-white/[0.08] rounded-xl text-xs text-white placeholder:text-zinc-500 outline-none focus:border-white/25 transition-colors"
                  />
                </div>
              )}

              <div className="max-h-[40vh] overflow-y-auto overscroll-contain rounded-xl border border-white/[0.07] bg-[#09090c] divide-y divide-white/[0.05] no-scrollbar">
                {filteredAlbumTracks.length === 0 ? (
                  <div className="py-8 text-center text-xs text-zinc-500">
                    {pickLang(language, {
                      vi: 'Không tìm thấy bài hát phù hợp.',
                      en: 'No matching tracks found.',
                      ja: '一致する曲が見つかりません。',
                      zh: '未找到匹配的歌曲。',
                      ko: '일치하는 트랙이 없습니다.',
                    })}
                  </div>
                ) : (
                  filteredAlbumTracks.map((track) => {
                    const isPureLocal = track.source === 'local';
                    const isChecked = !isPureLocal && selectedIds.has(track.id);
                    const state = albumRowStates.get(track.id);
                    const durText = formatDuration(track.duration_secs);

                    return (
                      <div
                        key={track.id}
                        onClick={() => handleToggleTrack(track)}
                        className={`flex items-center gap-2.5 px-3 py-2 transition-colors ${
                          isPureLocal
                            ? 'opacity-55 cursor-not-allowed'
                            : isChecked
                            ? 'bg-white/[0.05] hover:bg-white/[0.07] cursor-pointer'
                            : 'hover:bg-white/[0.04] cursor-pointer'
                        }`}
                      >
                        <button
                          type="button"
                          disabled={isPureLocal}
                          onClick={(e) => {
                            e.stopPropagation();
                            handleToggleTrack(track);
                          }}
                          aria-label={sanitizeTrackTitle(track.title)}
                          className={`w-4 h-4 rounded border flex items-center justify-center shrink-0 transition-colors ${
                            isPureLocal
                              ? 'border-white/15 bg-white/5 cursor-not-allowed'
                              : isChecked
                              ? 'border-transparent cursor-pointer'
                              : 'border-white/25 bg-transparent cursor-pointer'
                          }`}
                          style={isChecked ? { backgroundColor: accentColor } : undefined}
                        >
                          {isChecked && <Check className="w-3 h-3 stroke-[3]" style={{ color: ctaTextColor }} />}
                        </button>

                        <div className="w-8 h-8 rounded-md overflow-hidden bg-[#141414] shrink-0 border border-white/[0.06]">
                          <img
                            src={optimizeThumbnailUrl(track.cover_art || undefined, track.path_or_url || track.id)}
                            alt={track.title}
                            referrerPolicy="no-referrer"
                            onError={(e) => handleImageError(e, track.path_or_url || track.id)}
                            loading="lazy"
                            className="w-full h-full object-cover"
                          />
                        </div>

                        <div className="min-w-0 flex-1">
                          <p className="text-xs font-medium text-white truncate">
                            {sanitizeTrackTitle(track.title)}
                          </p>
                          <p className="text-[11px] text-zinc-400 truncate">
                            {track.artist}
                            {durText ? ` • ${durText}` : ''}
                          </p>
                        </div>

                        <div className="flex items-center gap-1.5 shrink-0">
                          {state?.hasLocalVideo ? (
                            <span className="text-[9px] font-mono font-bold px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-300 border border-emerald-500/30">
                              {pickLang(language, {
                                vi: 'ĐÃ CÓ VIDEO',
                                en: 'VIDEO',
                                ja: '動画あり',
                                zh: '已有视频',
                                ko: '비디오 있음',
                              })}
                            </span>
                          ) : state?.hasLocalAudio ? (
                            <span className="text-[9px] font-mono font-semibold px-1.5 py-0.5 rounded bg-cyan-500/10 text-cyan-300 border border-cyan-500/25">
                              {pickLang(language, {
                                vi: 'ĐÃ TẢI NHẠC',
                                en: 'AUDIO',
                                ja: '保存済み',
                                zh: '已下音乐',
                                ko: '음악 있음',
                              })}
                            </span>
                          ) : null}

                          <span className="text-[9px] font-mono uppercase px-1.5 py-0.5 rounded bg-white/[0.05] text-zinc-400 border border-white/[0.07]">
                            {track.source}
                          </span>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="flex items-center justify-end gap-2.5 px-5 py-3.5 border-t border-white/[0.07] bg-[#0a0a0e] shrink-0">
          <button
            type="button"
            onClick={onClose}
            className="px-4 py-2 rounded-xl text-xs font-medium text-zinc-300 hover:text-white bg-white/[0.05] hover:bg-white/[0.09] border border-white/[0.08] transition-colors cursor-pointer"
          >
            {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
          </button>

          <button
            type="button"
            disabled={confirmDisabled}
            onClick={handleConfirm}
            style={{ backgroundColor: accentColor, color: ctaTextColor }}
            className="px-4 py-2 rounded-xl text-xs font-semibold inline-flex items-center gap-1.5 shadow-lg transition-all hover:brightness-110 active:scale-[0.98] disabled:opacity-40 disabled:cursor-not-allowed cursor-pointer"
          >
            <Download className="w-3.5 h-3.5" />
            <span>
              {isAlbum
                ? pickLang(language, {
                    vi: `Tải xuống (${selectedIds.size} bài)`,
                    en: `Download (${selectedIds.size})`,
                    ja: `ダウンロード (${selectedIds.size}曲)`,
                    zh: `开始下载 (${selectedIds.size} 首)`,
                    ko: `다운로드 (${selectedIds.size}곡)`,
                  })
                : mode === 'video' && supportsVideoForTarget
                ? pickLang(language, {
                    vi: 'Tải Video MP4',
                    en: 'Download Video MP4',
                    ja: 'MP4動画をダウンロード',
                    zh: '下载 MP4 视频',
                    ko: 'MP4 비디오 다운로드',
                  })
                : pickLang(language, {
                    vi: 'Tải nhạc',
                    en: 'Download Audio',
                    ja: '音楽をダウンロード',
                    zh: '下载音乐',
                    ko: '오디오 다운로드',
                  })}
            </span>
          </button>
        </div>
      </div>
    </div>
  );
};
