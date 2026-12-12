import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Check,
  Disc3,
  Image as ImageIcon,
  Library,
  Loader2,
  Play,
  Plus,
  Search,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import { CatalogAlbum, CatalogTrack, catalogTrackToTrack, completeCatalogTrack, createCatalogTrack, createCatalogUploadTicket, deleteCatalogAlbum, deleteCatalogTrack, fetchCatalog, getCatalogStreamUrl, resolveTrackArtwork, uploadCatalogAudio } from '../services/catalog';
import { LanguageCode, pickLang } from '../locales/i18n';
import { Track } from '../types';
import { getContrastTextColor, handleImageError, optimizeThumbnailUrl } from '../utils/trackUtils';

interface MusicCatalogViewProps {
  language: LanguageCode;
  accentColor: string;
  themeMode: 'dark' | 'light';
  isAdmin: boolean;
  onPlayTrack: (track: Track) => void;
  showNotification: (message: string) => void;
}

interface UploadFormState {
  title: string;
  artist: string;
  album: string;
  coverUrl: string;
  trackNo: string;
  file: File | null;
  durationSecs: number;
}

const EMPTY_FORM: UploadFormState = {
  title: '',
  artist: '',
  album: '',
  coverUrl: '',
  trackNo: '1',
  file: null,
  durationSecs: 0,
};

function readAudioDuration(file: File): Promise<number> {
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
  isAdmin,
  onPlayTrack,
  showNotification,
}) => {
  const isLight = themeMode === 'light';
  const [albums, setAlbums] = useState<CatalogAlbum[]>([]);
  const [tracks, setTracks] = useState<CatalogTrack[]>([]);
  const [loading, setLoading] = useState(true);
  const [query, setQuery] = useState('');
  const [uploadOpen, setUploadOpen] = useState(false);
  const [busyTrackId, setBusyTrackId] = useState<string | null>(null);
  const [form, setForm] = useState<UploadFormState>(EMPTY_FORM);
  const [uploading, setUploading] = useState(false);
  const [artworkLoading, setArtworkLoading] = useState(false);

  const loadCatalog = useCallback(async () => {
    setLoading(true);
    try {
      const data = await fetchCatalog(isAdmin);
      if (!data) {
        showNotification(
          pickLang(language, {
            vi: 'Không tải được kho nhạc. Kiểm tra đăng nhập/Supabase.',
            en: 'Could not load the music library. Check login/Supabase.',
            ja: '音楽ライブラリを読み込めません。ログイン/Supabase を確認してください。',
            zh: '无法加载音乐库。请检查登录/Supabase。',
            ko: '음악 라이브러리를 불러올 수 없습니다. 로그인/Supabase를 확인하세요.',
          })
        );
        return;
      }
      setAlbums(data.albums);
      setTracks(data.tracks);
    } finally {
      setLoading(false);
    }
  }, [isAdmin, language, showNotification]);

  useEffect(() => {
    void loadCatalog();
  }, [loadCatalog]);

  const filteredTracks = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return tracks;
    return tracks.filter(track =>
      `${track.title} ${track.artist} ${track.album}`.toLowerCase().includes(q)
    );
  }, [query, tracks]);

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
            ko: '곡이 준비되지 않았거나 재생 URL을 만들 수 없습니다.',
          })
        );
        return;
      }
      onPlayTrack(catalogTrackToTrack(track, url) as Track);
    } finally {
      setBusyTrackId(null);
    }
  };

  const handleDeleteTrack = async (track: CatalogTrack) => {
    if (!isAdmin || busyTrackId) return;
    const confirmed = window.confirm(
      pickLang(language, {
        vi: `Xóa "${track.title}" khỏi kho nhạc?`,
        en: `Delete "${track.title}" from the library?`,
        ja: `「${track.title}」をライブラリから削除しますか？`,
        zh: `从音乐库删除“${track.title}”？`,
        ko: `"${track.title}"을(를) 라이브러리에서 삭제할까요?`,
      })
    );
    if (!confirmed) return;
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
  };

  const handleDeleteAlbum = async (album: CatalogAlbum) => {
    if (!isAdmin) return;
    const confirmed = window.confirm(
      pickLang(language, {
        vi: `Xóa album "${album.title}" và toàn bộ bài hát?`,
        en: `Delete album "${album.title}" and all its tracks?`,
        ja: `アルバム「${album.title}」と全曲を削除しますか？`,
        zh: `删除专辑“${album.title}”及全部歌曲？`,
        ko: `앨범 "${album.title}"과(와) 모든 곡을 삭제할까요?`,
      })
    );
    if (!confirmed) return;
    if (await deleteCatalogAlbum(album.id)) {
      await loadCatalog();
      showNotification(
        pickLang(language, { vi: 'Đã xóa album.', en: 'Album deleted.', ja: 'アルバムを削除しました。', zh: '专辑已删除。', ko: '앨범을 삭제했습니다.' })
      );
    }
  };

  const openUpload = () => {
    setForm(EMPTY_FORM);
    setUploadOpen(true);
  };

  const handleFindArtwork = async () => {
    if (!form.title.trim()) return;
    setArtworkLoading(true);
    try {
      const url = await resolveTrackArtwork(form.title, form.artist, form.album);
      if (url) {
        setForm(prev => ({ ...prev, coverUrl: url }));
      } else {
        showNotification(
          pickLang(language, {
            vi: 'Không tìm thấy ảnh bìa phù hợp.',
            en: 'No matching cover art found.',
            ja: '一致するカバー画像が見つかりません。',
            zh: '未找到匹配的封面。',
            ko: '일치하는 커버 이미지를 찾지 못했습니다.',
          })
        );
      }
    } finally {
      setArtworkLoading(false);
    }
  };

  const handleFile = async (file: File | null) => {
    if (!file) {
      setForm(prev => ({ ...prev, file: null, durationSecs: 0 }));
      return;
    }
    const durationSecs = await readAudioDuration(file);
    setForm(prev => ({ ...prev, file, durationSecs }));
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!isAdmin || uploading) return;
    const file = form.file;
    const title = form.title.trim();
    const artist = form.artist.trim() || 'Unknown Artist';
    const album = form.album.trim() || 'Singles';
    if (!file || !title) {
      showNotification(
        pickLang(language, { vi: 'Cần nhập tên bài và chọn file audio.', en: 'Enter a title and choose an audio file.', ja: '曲名と音声ファイルを入力してください。', zh: '请输入歌曲名并选择音频文件。', ko: '곡명과 오디오 파일을 입력하세요.' })
      );
      return;
    }
    setUploading(true);
    try {
      const created = await createCatalogTrack({
        title,
        artist,
        album,
        durationSecs: form.durationSecs,
        trackNo: Number(form.trackNo) || 1,
        coverUrl: form.coverUrl.trim() || null,
      });
      if (!created) throw new Error('track');
      const ticket = await createCatalogUploadTicket(created.track.id, file);
      if (!ticket) throw new Error('ticket');
      const uploaded = await uploadCatalogAudio(ticket, file);
      if (!uploaded) throw new Error('upload');
      const completed = await completeCatalogTrack(created.track.id, {
        durationSecs: form.durationSecs,
        coverUrl: form.coverUrl.trim() || null,
      });
      if (!completed) throw new Error('complete');
      setUploadOpen(false);
      setForm(EMPTY_FORM);
      await loadCatalog();
      showNotification(
        pickLang(language, { vi: 'Đã thêm bài hát vào kho nhạc.', en: 'Track added to the library.', ja: 'ライブラリに曲を追加しました。', zh: '歌曲已添加到音乐库。', ko: '곡을 라이브러리에 추가했습니다.' })
      );
    } catch {
      showNotification(
        pickLang(language, {
          vi: 'Tải bài hát thất bại. Kiểm tra đăng nhập admin, SQL catalog và bucket Storage.',
          en: 'Upload failed. Check admin login, catalog SQL, and the Storage bucket.',
          ja: 'アップロードに失敗しました。管理者ログイン、SQL、Storage バケットを確認してください。',
          zh: '上传失败。请检查管理员登录、catalog SQL 和 Storage 桶。',
          ko: '업로드에 실패했습니다. 관리자 로그인, catalog SQL, Storage 버킷을 확인하세요.',
        })
      );
    } finally {
      setUploading(false);
    }
  };

  const shellCls = isLight ? 'bg-[#f8f7f2] text-slate-900' : 'bg-[#07070a] text-white';
  const cardCls = isLight ? 'bg-white border-slate-200' : 'bg-[#0e0e14] border-white/[0.08]';
  const mutedCls = isLight ? 'text-slate-500' : 'text-zinc-400';

  if (!isAdmin) {
    return (
      <div className={`h-full flex items-center justify-center ${shellCls}`}>
        <div className={`${cardCls} border rounded-2xl p-8 text-center`}>
          <Library className="w-8 h-8 mx-auto mb-3" style={{ color: accentColor }} />
          <p className="text-sm font-semibold">
            {pickLang(language, { vi: 'Kho nhạc chỉ dành cho admin.', en: 'Music library is admin-only.', ja: '音楽ライブラリは管理者専用です。', zh: '音乐库仅限管理员。', ko: '음악 라이브러리는 관리자 전용입니다.' })}
          </p>
        </div>
      </div>
    );
  }

  return (
    <div className={`h-full overflow-y-auto no-scrollbar ${shellCls}`}>
      <div className="max-w-6xl mx-auto px-5 py-6 space-y-5">
        <div className="flex items-center justify-between gap-3 flex-wrap">
          <div>
            <h1 className="text-xl font-bold tracking-tight flex items-center gap-2">
              <Library className="w-5 h-5" style={{ color: accentColor }} />
              {pickLang(language, { vi: 'Kho nhạc', en: 'Music Library', ja: '音楽ライブラリ', zh: '音乐库', ko: '음악 라이브러리' })}
            </h1>
            <p className={`text-xs mt-1 ${mutedCls}`}>
              {pickLang(language, {
                vi: 'Catalog riêng của Spytify · audio lưu private trên Supabase Storage',
                en: 'Private Spytify catalog · audio stored privately in Supabase Storage',
                ja: 'Spytify 専用カタログ · 音声は Supabase Storage に非公開保存',
                zh: 'Spytify 私有目录 · 音频私密存储在 Supabase Storage',
                ko: 'Spytify 전용 카탈로그 · 오디오는 Supabase Storage에 비공개 저장',
              })}
            </p>
          </div>
          <div className="flex items-center gap-2">
            <div className={`flex items-center gap-2 px-3 py-2 rounded-xl border ${cardCls}`}>
              <Search className={`w-3.5 h-3.5 ${mutedCls}`} />
              <input
                value={query}
                onChange={e => setQuery(e.target.value)}
                placeholder={pickLang(language, { vi: 'Tìm bài, album, ca sĩ...', en: 'Search tracks, albums, artists...', ja: '曲・アルバム・アーティストを検索...', zh: '搜索歌曲、专辑、歌手...', ko: '곡, 앨범, 아티스트 검색...' })}
                className="bg-transparent outline-none text-xs w-52 placeholder:text-zinc-500"
              />
            </div>
            <button
              type="button"
              onClick={openUpload}
              className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-2 cursor-pointer"
              style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
            >
              <Plus className="w-4 h-4" />
              {pickLang(language, { vi: 'Thêm bài', en: 'Add track', ja: '曲を追加', zh: '添加歌曲', ko: '곡 추가' })}
            </button>
          </div>
        </div>

        {loading ? (
          <div className={`${cardCls} border rounded-2xl p-10 flex items-center justify-center gap-2 text-xs ${mutedCls}`}>
            <Loader2 className="w-4 h-4 animate-spin" />
            {pickLang(language, { vi: 'Đang tải kho nhạc...', en: 'Loading library...', ja: '読み込み中...', zh: '加载中...', ko: '불러오는 중...' })}
          </div>
        ) : filteredTracks.length === 0 ? (
          <div className={`${cardCls} border rounded-2xl p-10 text-center`}>
            <Disc3 className={`w-8 h-8 mx-auto mb-3 ${mutedCls}`} />
            <p className="text-sm font-semibold">
              {pickLang(language, { vi: 'Kho nhạc đang trống.', en: 'Your library is empty.', ja: 'ライブラリは空です。', zh: '音乐库为空。', ko: '라이브러리가 비어 있습니다.' })}
            </p>
            <p className={`text-xs mt-1 ${mutedCls}`}>
              {pickLang(language, { vi: 'Bấm "Thêm bài" để upload file audio đầu tiên.', en: 'Click "Add track" to upload your first audio file.', ja: '「曲を追加」から最初の音声をアップロードしてください。', zh: '点击“添加歌曲”上传第一个音频。', ko: '"곡 추가"로 첫 오디오를 업로드하세요.' })}
            </p>
          </div>
        ) : (
          <div className={`${cardCls} border rounded-2xl overflow-hidden`}>
            <div className={`grid grid-cols-[40px_1fr_120px_90px_80px] gap-3 px-4 py-2.5 text-[10px] uppercase tracking-wider font-semibold ${mutedCls} border-b ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
              <span>#</span>
              <span>{pickLang(language, { vi: 'Bài hát', en: 'Track', ja: '曲', zh: '歌曲', ko: '곡' })}</span>
              <span>{pickLang(language, { vi: 'Album', en: 'Album', ja: 'アルバム', zh: '专辑', ko: '앨범' })}</span>
              <span>{pickLang(language, { vi: 'Thời lượng', en: 'Duration', ja: '時間', zh: '时长', ko: '길이' })}</span>
              <span />
            </div>
            {filteredTracks.map((track, index) => {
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
                    <button
                      type="button"
                      onClick={() => void handleDeleteTrack(track)}
                      className="w-7 h-7 rounded-lg flex items-center justify-center text-red-400 hover:bg-red-500/10 cursor-pointer"
                      title="Delete"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </span>
                </div>
              );
            })}
          </div>
        )}

        {albums.length > 0 && (
          <div className={`${cardCls} border rounded-2xl p-4`}>
            <h2 className="text-xs font-semibold uppercase tracking-wider mb-3">
              {pickLang(language, { vi: 'Album', en: 'Albums', ja: 'アルバム', zh: '专辑', ko: '앨범' })} ({albums.length})
            </h2>
            <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-3">
              {albums.map(album => (
                <div key={album.id} className={`rounded-xl border overflow-hidden group ${cardCls}`}>
                  <div className="aspect-square bg-black/30 relative">
                    {album.cover_url ? (
                      <img
                        src={optimizeThumbnailUrl(album.cover_url, album.id, 'card')}
                        alt={album.title}
                        className="w-full h-full object-cover"
                        onError={e => handleImageError(e, album.id)}
                      />
                    ) : (
                      <div className="w-full h-full flex items-center justify-center"><Disc3 className={`w-8 h-8 ${mutedCls}`} /></div>
                    )}
                    <button
                      type="button"
                      onClick={() => void handleDeleteAlbum(album)}
                      className="absolute top-1.5 right-1.5 w-7 h-7 rounded-lg bg-black/60 text-red-300 opacity-0 group-hover:opacity-100 flex items-center justify-center cursor-pointer"
                      title="Delete album"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </div>
                  <div className="p-2.5">
                    <p className="text-xs font-semibold truncate">{album.title}</p>
                    <p className={`text-[11px] truncate ${mutedCls}`}>{album.artist}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}
      </div>

      {uploadOpen && (
        <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4" onClick={() => !uploading && setUploadOpen(false)}>
          <form
            onSubmit={handleSubmit}
            onClick={e => e.stopPropagation()}
            className={`w-full max-w-lg rounded-2xl border p-5 shadow-2xl ${isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'}`}
          >
            <div className="flex items-center justify-between gap-3 mb-4">
              <div className="flex items-center gap-2">
                <span className="w-9 h-9 rounded-xl flex items-center justify-center" style={{ backgroundColor: `${accentColor}20`, color: accentColor }}>
                  <Upload className="w-4 h-4" />
                </span>
                <div>
                  <h3 className="text-sm font-semibold">
                    {pickLang(language, { vi: 'Thêm bài vào kho nhạc', en: 'Add track to library', ja: 'ライブラリに曲を追加', zh: '添加歌曲到音乐库', ko: '라이브러리에 곡 추가' })}
                  </h3>
                  <p className={`text-[11px] ${mutedCls}`}>
                    {pickLang(language, { vi: 'Chỉ admin có quyền upload.', en: 'Admin-only upload.', ja: '管理者のみアップロード可能。', zh: '仅管理员可上传。', ko: '관리자만 업로드할 수 있습니다.' })}
                  </p>
                </div>
              </div>
              <button type="button" onClick={() => setUploadOpen(false)} disabled={uploading} className="w-8 h-8 rounded-lg hover:bg-white/10 flex items-center justify-center cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <label className="col-span-2 text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Tên bài *', en: 'Title *', ja: '曲名 *', zh: '歌曲名 *', ko: '곡명 *' })}</span>
                <input value={form.title} onChange={e => setForm(prev => ({ ...prev, title: e.target.value }))} required className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Ca sĩ', en: 'Artist', ja: 'アーティスト', zh: '歌手', ko: '아티스트' })}</span>
                <input value={form.artist} onChange={e => setForm(prev => ({ ...prev, artist: e.target.value }))} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Album', en: 'Album', ja: 'アルバム', zh: '专辑', ko: '앨범' })}</span>
                <input value={form.album} onChange={e => setForm(prev => ({ ...prev, album: e.target.value }))} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'Số track', en: 'Track no.', ja: '曲番号', zh: '曲序', ko: '트랙 번호' })}</span>
                <input type="number" min={1} value={form.trackNo} onChange={e => setForm(prev => ({ ...prev, trackNo: e.target.value }))} className={`w-full px-3 py-2 rounded-xl border outline-none ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`} />
              </label>
              <label className="text-xs">
                <span className={`block mb-1 font-medium ${mutedCls}`}>{pickLang(language, { vi: 'File audio *', en: 'Audio file *', ja: '音声ファイル *', zh: '音频文件 *', ko: '오디오 파일 *' })}</span>
                <input
                  type="file"
                  accept="audio/*,.mp3,.m4a,.flac,.wav,.ogg,.opus,.aac"
                  onChange={e => void handleFile(e.target.files?.[0] || null)}
                  className={`w-full px-2 py-1.5 rounded-xl border text-[11px] ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                />
              </label>
            </div>

            <div className="mt-3 flex items-center gap-3">
              <div className={`w-16 h-16 rounded-xl overflow-hidden border shrink-0 ${isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#09090c] border-white/[0.08]'}`}>
                {form.coverUrl ? (
                  <img src={form.coverUrl} alt="cover" className="w-full h-full object-cover" onError={e => handleImageError(e, form.title)} />
                ) : (
                  <span className={`w-full h-full flex items-center justify-center ${mutedCls}`}><ImageIcon className="w-5 h-5" /></span>
                )}
              </div>
              <div className="flex-1 min-w-0">
                <input
                  value={form.coverUrl}
                  onChange={e => setForm(prev => ({ ...prev, coverUrl: e.target.value }))}
                  placeholder={pickLang(language, { vi: 'URL ảnh bìa (hoặc tự tìm)', en: 'Cover URL (or auto-find)', ja: 'カバーURL（自動検索可）', zh: '封面 URL（或自动查找）', ko: '커버 URL(자동 검색 가능)' })}
                  className={`w-full px-3 py-2 rounded-xl border outline-none text-xs ${isLight ? 'bg-slate-50 border-slate-300' : 'bg-[#09090c] border-white/[0.08]'}`}
                />
                <button
                  type="button"
                  onClick={() => void handleFindArtwork()}
                  disabled={artworkLoading || !form.title.trim()}
                  className={`mt-1.5 px-3 py-1.5 rounded-lg text-[11px] font-medium flex items-center gap-1.5 cursor-pointer disabled:opacity-50 ${isLight ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'}`}
                >
                  {artworkLoading ? <Loader2 className="w-3 h-3 animate-spin" /> : <ImageIcon className="w-3 h-3" />}
                  {pickLang(language, { vi: 'Tìm ảnh bìa', en: 'Find cover art', ja: 'カバーを検索', zh: '查找封面', ko: '커버 찾기' })}
                </button>
              </div>
            </div>

            <div className="mt-4 flex items-center justify-end gap-2">
              <button type="button" onClick={() => setUploadOpen(false)} disabled={uploading} className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer ${isLight ? 'bg-slate-100' : 'bg-white/[0.06]'}`}>
                {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
              </button>
              <button
                type="submit"
                disabled={uploading || !form.file || !form.title.trim()}
                className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-2 cursor-pointer disabled:opacity-50"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                {uploading ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                {uploading
                  ? pickLang(language, { vi: 'Đang tải...', en: 'Uploading...', ja: 'アップロード中...', zh: '上传中...', ko: '업로드 중...' })
                  : pickLang(language, { vi: 'Lưu bài hát', en: 'Save track', ja: '曲を保存', zh: '保存歌曲', ko: '곡 저장' })}
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
};
