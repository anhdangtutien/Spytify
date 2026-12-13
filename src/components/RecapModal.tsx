import React, { useEffect, useMemo, useState } from 'react';
import { X, Download, Sparkles, Headphones, Disc, Heart, Music2, Check } from 'lucide-react';
import { HistoryItem, User, UserStats } from '../types';
import { LanguageCode, pickLang } from '../locales/i18n';
import { computeSpytifyRecap, computeSpytifyRecapNative, SpytifyRecapSummary, RecapVibeKey } from '../utils/recapStats';
import { getReadableAccentColor } from '../utils/trackUtils';

interface RecapModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentUser: User | null;
  history: HistoryItem[];
  stats: UserStats;
  favoritesCount: number;
  albumsCount: number;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  language?: LanguageCode;
}

function getVibeLabel(vibe: RecapVibeKey, language: LanguageCode): string {
  switch (vibe) {
    case 'night_owl':
      return pickLang(language, {
        vi: 'Cú đêm âm nhạc',
        en: 'Midnight Listener',
        ja: 'ミッドナイト・リスナー',
        zh: '深夜听歌党',
        ko: '심야 리스너',
      });
    case 'early_bird':
      return pickLang(language, {
        vi: 'Khởi đầu ngày mới',
        en: 'Morning Rhythm',
        ja: 'モーニング・バイブ',
        zh: '晨间旋律家',
        ko: '모닝 리스너',
      });
    case 'afternoon_groover':
      return pickLang(language, {
        vi: 'Năng lượng buổi chiều',
        en: 'Afternoon Groover',
        ja: 'アフタヌーン・グルーヴ',
        zh: '午后漫游者',
        ko: '오후 그루버',
      });
    default:
      return pickLang(language, {
        vi: 'Người du hành giai điệu',
        en: 'Sound Explorer',
        ja: 'サウンド・エクスプローラー',
        zh: '旋律探索家',
        ko: '사운드 탐험가',
      });
  }
}

export const RecapModal: React.FC<RecapModalProps> = ({
  isOpen,
  onClose,
  currentUser,
  history,
  stats,
  favoritesCount,
  albumsCount,
  accentColor = '#ff2a55',
  themeMode = 'dark',
  language = 'vi',
}) => {
  const isLight = themeMode === 'light';
  const effectiveAccent = getReadableAccentColor(accentColor, themeMode);
  const [exported, setExported] = useState(false);

  const [summary, setSummary] = useState<SpytifyRecapSummary>(() =>
    computeSpytifyRecap({ history, stats, favoritesCount, albumsCount })
  );

  useEffect(() => {
    let cancelled = false;
    computeSpytifyRecapNative({ history, stats, favoritesCount, albumsCount })
      .then(result => {
        if (!cancelled) setSummary(result);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [history, stats, favoritesCount, albumsCount]);

  if (!isOpen) return null;

  const vibeLabel = getVibeLabel(summary.vibeKey, language);
  const displayName =
    currentUser?.display_name || currentUser?.username || 'Spytify Listener';

  const handleExportPng = () => {
    try {
      const canvas = document.createElement('canvas');
      canvas.width = 1080;
      canvas.height = 1350;
      const ctx = canvas.getContext('2d');
      if (!ctx) return;

      // Background gradient
      const bg = ctx.createLinearGradient(0, 0, 1080, 1350);
      if (isLight) {
        bg.addColorStop(0, '#f8fafc');
        bg.addColorStop(1, '#e2e8f0');
      } else {
        bg.addColorStop(0, '#090b10');
        bg.addColorStop(0.55, '#11161f');
        bg.addColorStop(1, '#07090d');
      }
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, 1080, 1350);

      // Subtle accent radial aura
      const aura = ctx.createRadialGradient(840, 180, 20, 840, 180, 560);
      aura.addColorStop(0, `${effectiveAccent}44`);
      aura.addColorStop(1, 'rgba(0,0,0,0)');
      ctx.fillStyle = aura;
      ctx.fillRect(0, 0, 1080, 1350);

      const fgPrimary = isLight ? '#0f172a' : '#f8fafc';
      const fgMuted = isLight ? '#475569' : '#94a3b8';
      const cardBg = isLight ? 'rgba(255,255,255,0.82)' : 'rgba(255,255,255,0.05)';
      const cardBorder = isLight ? 'rgba(15,23,42,0.1)' : 'rgba(255,255,255,0.12)';

      // Header
      ctx.fillStyle = effectiveAccent;
      ctx.font = '700 28px Inter, system-ui, sans-serif';
      ctx.fillText(`SPYTIFY RECAP ${summary.year}`, 76, 108);

      ctx.fillStyle = fgPrimary;
      ctx.font = '800 54px Inter, system-ui, sans-serif';
      ctx.fillText(displayName.slice(0, 26), 76, 176);

      ctx.fillStyle = fgMuted;
      ctx.font = '500 26px Inter, system-ui, sans-serif';
      ctx.fillText(`${vibeLabel} · ${summary.peakHour}:00`, 76, 224);

      // Hero Minutes Card
      ctx.fillStyle = cardBg;
      ctx.strokeStyle = cardBorder;
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.roundRect(76, 270, 928, 220, 28);
      ctx.fill();
      ctx.stroke();

      ctx.fillStyle = fgMuted;
      ctx.font = '600 24px Inter, system-ui, sans-serif';
      ctx.fillText(
        pickLang(language, {
          vi: 'TỔNG THỜI GIAN NGHE ƯỚC TÍNH',
          en: 'ESTIMATED LISTENING TIME',
          ja: '推定再生時間',
          zh: '预计收听时长',
          ko: '예상 감상 시간',
        }),
        114,
        326
      );

      ctx.fillStyle = fgPrimary;
      ctx.font = '800 72px Inter, system-ui, sans-serif';
      ctx.fillText(
        `${summary.estimatedMinutes.toLocaleString()} min`,
        114,
        412
      );

      ctx.fillStyle = effectiveAccent;
      ctx.font = '600 26px Inter, system-ui, sans-serif';
      ctx.fillText(
        `${summary.totalPlays} plays · ${summary.favoritesCount} favorites · ${summary.albumsCount} albums`,
        114,
        458
      );

      // Top Artists section
      ctx.fillStyle = fgMuted;
      ctx.font = '700 24px Inter, system-ui, sans-serif';
      ctx.fillText(
        pickLang(language, {
          vi: 'TOP NGHỆ SĨ',
          en: 'TOP ARTISTS',
          ja: 'トップアーティスト',
          zh: '热门歌手',
          ko: '인기 아티스트',
        }),
        76,
        558
      );

      const artists = summary.topArtists.slice(0, 5);
      artists.forEach((art, idx) => {
        const y = 594 + idx * 66;
        ctx.fillStyle = fgPrimary;
        ctx.font = '700 28px Inter, system-ui, sans-serif';
        ctx.fillText(`${idx + 1}. ${art.name.slice(0, 34)}`, 76, y + 26);

        ctx.fillStyle = fgMuted;
        ctx.font = '600 22px Inter, system-ui, sans-serif';
        ctx.fillText(`${art.plays}`, 960, y + 26);

        ctx.fillStyle = cardBorder;
        ctx.fillRect(76, y + 40, 928, 8);
        ctx.fillStyle = effectiveAccent;
        ctx.fillRect(76, y + 40, Math.round((928 * art.percent) / 100), 8);
      });

      // Top Tracks section
      ctx.fillStyle = fgMuted;
      ctx.font = '700 24px Inter, system-ui, sans-serif';
      ctx.fillText(
        pickLang(language, {
          vi: 'TOP BÀI HÁT',
          en: 'TOP TRACKS',
          ja: 'トップトラック',
          zh: '热门歌曲',
          ko: '인기 트랙',
        }),
        76,
        968
      );

      const tracks = summary.topTracks.slice(0, 4);
      tracks.forEach((tr, idx) => {
        const y = 1002 + idx * 68;
        ctx.fillStyle = cardBg;
        ctx.beginPath();
        ctx.roundRect(76, y, 928, 56, 14);
        ctx.fill();

        ctx.fillStyle = fgPrimary;
        ctx.font = '600 24px Inter, system-ui, sans-serif';
        ctx.fillText(`${idx + 1}. ${tr.title.slice(0, 32)} — ${tr.artist.slice(0, 20)}`, 98, y + 36);
      });

      ctx.fillStyle = fgMuted;
      ctx.font = '500 20px Inter, system-ui, sans-serif';
      ctx.fillText('Generated by Spytify v1.4.1', 76, 1300);

      const url = canvas.toDataURL('image/png');
      const link = document.createElement('a');
      link.href = url;
      link.download = `spytify-recap-${summary.year}.png`;
      document.body.appendChild(link);
      link.click();
      link.remove();
      setExported(true);
      window.setTimeout(() => setExported(false), 2500);
    } catch (err) {
      console.warn('[Recap] Failed exporting PNG:', err);
    }
  };

  return (
    <div
      className="fixed inset-0 z-[99999] flex items-center justify-center p-3 sm:p-5 bg-black/80 backdrop-blur-md animate-in fade-in duration-150"
      onClick={onClose}
    >
      <div
        className={`relative w-full max-w-2xl max-h-[88dvh] flex flex-col rounded-2xl border shadow-2xl overflow-hidden ${
          isLight
            ? 'bg-white border-slate-200 text-slate-900'
            : 'bg-[#0a0a0a] border-white/[0.1] text-zinc-100'
        }`}
        onClick={e => e.stopPropagation()}
      >
        {/* Top Accent Banner */}
        <div
          className="px-5 py-4 border-b flex items-center justify-between gap-3 shrink-0"
          style={{
            background: isLight
              ? `linear-gradient(120deg, ${effectiveAccent}14, transparent)`
              : `linear-gradient(120deg, ${effectiveAccent}24, rgba(15,17,24,0.85))`,
            borderColor: isLight ? 'rgba(15,23,42,0.08)' : 'rgba(255,255,255,0.08)',
          }}
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <div
              className="w-9 h-9 rounded-xl flex items-center justify-center shrink-0"
              style={{ backgroundColor: `${effectiveAccent}25`, color: effectiveAccent }}
            >
              <Sparkles className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <h2 className="text-sm font-bold tracking-tight truncate">
                {pickLang(language, {
                  vi: `Spytify Recap ${summary.year}`,
                  en: `Spytify Recap ${summary.year}`,
                  ja: `Spytify リキャップ ${summary.year}`,
                  zh: `Spytify 年度回顾 ${summary.year}`,
                  ko: `Spytify 리캡 ${summary.year}`,
                })}
              </h2>
              <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                {displayName} · {vibeLabel}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              onClick={handleExportPng}
              className={`px-3 py-1.5 rounded-lg text-xs font-semibold flex items-center gap-1.5 transition-colors cursor-pointer ${
                isLight
                  ? 'bg-slate-900 text-white hover:bg-slate-800'
                  : 'bg-white text-zinc-950 hover:bg-zinc-200'
              }`}
            >
              {exported ? <Check className="w-3.5 h-3.5" /> : <Download className="w-3.5 h-3.5" />}
              <span>
                {exported
                  ? pickLang(language, {
                      vi: 'Đã lưu ảnh',
                      en: 'Saved PNG',
                      ja: '保存完了',
                      zh: '已保存',
                      ko: '저장됨',
                    })
                  : pickLang(language, {
                      vi: 'Xuất thẻ PNG',
                      en: 'Export PNG',
                      ja: 'PNG保存',
                      zh: '导出图片',
                      ko: 'PNG 저장',
                    })}
              </span>
            </button>
            <button
              type="button"
              onClick={onClose}
              aria-label={pickLang(language, {
                vi: 'Đóng',
                en: 'Close',
                ja: '閉じる',
                zh: '关闭',
                ko: '닫기',
              })}
              className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
                isLight
                  ? 'text-slate-500 hover:text-slate-900 hover:bg-slate-200/70'
                  : 'text-zinc-400 hover:text-white hover:bg-white/[0.08]'
              }`}
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {/* Recap Body */}
        <div className="p-5 overflow-y-auto space-y-4 no-scrollbar">
          {/* Summary KPI Grid */}
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
            <div
              className={`p-3.5 rounded-xl border ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <div className="flex items-center gap-1.5 text-[11px] opacity-70">
                <Headphones className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Phút nghe',
                    en: 'Minutes',
                    ja: '再生分',
                    zh: '分钟数',
                    ko: '감상 분',
                  })}
                </span>
              </div>
              <p className="text-xl font-extrabold tabular-nums mt-1">
                {summary.estimatedMinutes.toLocaleString()}
              </p>
              <p className="text-[11px] opacity-60 tabular-nums">
                ~{summary.estimatedHours}h
              </p>
            </div>

            <div
              className={`p-3.5 rounded-xl border ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <div className="flex items-center gap-1.5 text-[11px] opacity-70">
                <Music2 className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Lượt phát',
                    en: 'Plays',
                    ja: '再生回数',
                    zh: '播放次数',
                    ko: '재생 횟수',
                  })}
                </span>
              </div>
              <p className="text-xl font-extrabold tabular-nums mt-1">{summary.totalPlays}</p>
              <p className="text-[11px] opacity-60">
                {pickLang(language, {
                  vi: `Cao điểm ${summary.peakHour}:00`,
                  en: `Peak ${summary.peakHour}:00`,
                  ja: `ピーク ${summary.peakHour}:00`,
                  zh: `高峰 ${summary.peakHour}:00`,
                  ko: `피크 ${summary.peakHour}:00`,
                })}
              </p>
            </div>

            <div
              className={`p-3.5 rounded-xl border ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <div className="flex items-center gap-1.5 text-[11px] opacity-70">
                <Heart className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Yêu thích',
                    en: 'Favorites',
                    ja: 'お気に入り',
                    zh: '已收藏',
                    ko: '좋아요',
                  })}
                </span>
              </div>
              <p className="text-xl font-extrabold tabular-nums mt-1">{summary.favoritesCount}</p>
            </div>

            <div
              className={`p-3.5 rounded-xl border ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <div className="flex items-center gap-1.5 text-[11px] opacity-70">
                <Disc className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Album',
                    en: 'Albums',
                    ja: 'アルバム',
                    zh: '专辑',
                    ko: '앨범',
                  })}
                </span>
              </div>
              <p className="text-xl font-extrabold tabular-nums mt-1">{summary.albumsCount}</p>
            </div>
          </div>

          {/* Top Artists & Top Tracks */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-3.5">
            <div
              className={`p-4 rounded-xl border space-y-2.5 ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <h3 className="text-xs font-bold uppercase tracking-wider opacity-75">
                {pickLang(language, {
                  vi: 'Nghệ sĩ nghe nhiều nhất',
                  en: 'Top Artists',
                  ja: 'トップアーティスト',
                  zh: '最常听歌手',
                  ko: '최애 아티스트',
                })}
              </h3>
              {summary.topArtists.length === 0 ? (
                <p className="text-xs opacity-60 py-4">
                  {pickLang(language, {
                    vi: 'Nghe thêm nhạc để thống kê nghệ sĩ yêu thích của bạn.',
                    en: 'Play more tracks to unlock your top artists.',
                    ja: 'もっと聴くとトップアーティストが表示されます。',
                    zh: '多听几首歌即可解锁热门歌手榜单。',
                    ko: '음악을 더 들으면 인기 아티스트가 표시됩니다.',
                  })}
                </p>
              ) : (
                <div className="space-y-2.5">
                  {summary.topArtists.map((artist, idx) => (
                    <div key={artist.name} className="space-y-1">
                      <div className="flex items-center justify-between text-xs">
                        <span className="font-semibold truncate pr-2">
                          #{idx + 1} {artist.name}
                        </span>
                        <span className="text-[11px] tabular-nums opacity-70 shrink-0">
                          {artist.plays}
                        </span>
                      </div>
                      <div
                        className={`w-full h-1.5 rounded-full overflow-hidden ${
                          isLight ? 'bg-slate-200' : 'bg-white/[0.08]'
                        }`}
                      >
                        <div
                          className="h-full rounded-full"
                          style={{
                            width: `${artist.percent}%`,
                            backgroundColor: effectiveAccent,
                          }}
                        />
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>

            <div
              className={`p-4 rounded-xl border space-y-2.5 ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.07]'
              }`}
            >
              <h3 className="text-xs font-bold uppercase tracking-wider opacity-75">
                {pickLang(language, {
                  vi: 'Bài hát phát nhiều nhất',
                  en: 'Top Tracks',
                  ja: 'トップトラック',
                  zh: '最常听歌曲',
                  ko: '인기 트랙',
                })}
              </h3>
              {summary.topTracks.length === 0 ? (
                <p className="text-xs opacity-60 py-4">
                  {pickLang(language, {
                    vi: 'Chưa có dữ liệu lịch sử phát gần đây.',
                    en: 'No listening history recorded yet.',
                    ja: '再生履歴がまだありません。',
                    zh: '暂无收听历史。',
                    ko: '아직 재생 기록이 없습니다.',
                  })}
                </p>
              ) : (
                <div className="space-y-2">
                  {summary.topTracks.map((track, idx) => (
                    <div
                      key={track.id}
                      className={`flex items-center justify-between gap-2 px-2.5 py-1.5 rounded-lg ${
                        isLight ? 'bg-white border border-slate-200/70' : 'bg-white/[0.04]'
                      }`}
                    >
                      <div className="min-w-0 flex items-center gap-2">
                        <span
                          className="text-[11px] font-bold tabular-nums w-4 shrink-0"
                          style={{ color: idx === 0 ? effectiveAccent : undefined }}
                        >
                          {idx + 1}
                        </span>
                        <div className="min-w-0">
                          <p className="text-xs font-semibold truncate">{track.title}</p>
                          <p className="text-[11px] opacity-65 truncate">{track.artist}</p>
                        </div>
                      </div>
                      <span className="text-[11px] tabular-nums opacity-70 shrink-0">
                        ×{track.plays}
                      </span>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};
