import React from 'react';
import { Tv, Volume2, Layout, X, CheckCircle2, Sparkles } from 'lucide-react';
import { LanguageCode } from '../locales/i18n';

interface WhatsNewModalProps {
  isOpen: boolean;
  onClose: () => void;
  version: string;
  language?: LanguageCode;
  accentColor?: string;
}

export const WhatsNewModal: React.FC<WhatsNewModalProps> = ({
  isOpen,
  onClose,
  version,
  language = 'vi',
  accentColor = '#ff2a55',
}) => {
  if (!isOpen) return null;

  const isVi = language === 'vi';

  const features = [
    {
      icon: <Tv className="w-5 h-5 text-zinc-200" />,
      tag: isVi ? 'Phát nhạc thông minh • Audius -> YouTube' : 'Smart Playback • Audius Fallback',
      title: isVi ? 'Tự động chuyển bài Audius lỗi sang YouTube thay thế' : 'Auto-Fallback Failed Audius Tracks to YouTube',
      desc: isVi
        ? 'Khi bài hát Audius gặp lỗi stream hoặc giải mã, app tự động tìm trên YouTube theo tiêu đề/nghệ sĩ/thời lượng chuẩn khớp nhất, lưu cache nhanh và chuyển phát mượt mà.'
        : 'When an Audius track fails to stream or decode, Spytify automatically searches YouTube, picks the closest title/artist/duration match, caches it, and resumes playback seamlessly.',
    },
    {
      icon: <Sparkles className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Cộng đồng Spy Jam • Cloud & Thông báo' : 'Spy Jam • Banners & Welcome Dedupe',
      title: isVi ? 'Đồng bộ ảnh nền hồ sơ (Banner) & chống lặp thông báo chào mừng' : 'Cross-Device Banner Sync & Welcome Notice Deduplication',
      desc: isVi
        ? 'Đồng bộ đầy đủ ảnh nền và màu biểu ngữ hồ sơ qua Supabase trên mọi máy, đồng thời khóa bấm lặp khi tham gia máy chủ và gộp gọn thông báo chào mừng thành viên mới.'
        : 'Profile banners and banner colors now sync across devices via Supabase, while duplicate join welcome notices are prevented and collapsed cleanly.',
    },
    {
      icon: <Layout className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Cửa sổ & Trạng thái bạn bè / DM' : 'Titlebar Search & Presence Accuracy',
      title: isVi ? 'Double-click thanh tìm kiếm không nhảy cửa sổ & DM ổn định' : 'Clean Search Bar Double-Click & Stable DM / Presence',
      desc: isVi
        ? 'Bấm đúp trong thanh tìm kiếm trên thanh tiêu đề để chọn chữ không còn phóng to/thu nhỏ app, giữ nguyên vị trí bạn bè khi mở khung DM và ẩn trạng thái nghe cũ khi bạn bè offline.'
        : 'Double-clicking text inside the titlebar search box no longer maximizes/restores the window, DM sidebar preserves order on click, and offline friends hide stale listening states.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Cập nhật hệ thống & Thông minh' : 'Smart Auto-Updater',
      title: isVi ? 'Không báo bắt buộc sai & tự kiểm tra lại từ khay hệ thống' : 'Zero False Mandatory Popups & Tray-Aware Update Checks',
      desc: isVi
        ? 'Khử hoàn toàn lỗi báo bắt buộc cập nhật sai trên máy vừa tải hoặc đã ở bản mới nhất, tự kiểm tra lại khi mở app từ khay hệ thống và vượt giới hạn API GitHub.'
        : 'Eliminates false mandatory update locks on fresh installs or latest builds, re-checks cleanly when restored from tray, and adds a rate-limit-proof GitHub Releases fallback.',
    },
  ];

  return (
    <div 
      className="fixed inset-0 z-[130] flex items-center justify-center p-4 bg-black/80 backdrop-blur-md animate-fadeIn select-none"
      onClick={onClose}
    >
      <div
        className="w-full max-w-lg rounded-2xl bg-[#090a10] border border-white/15 shadow-[0_25px_70px_rgba(0,0,0,0.95)] overflow-hidden flex flex-col max-h-[85vh] animate-scaleUp text-white"
        onClick={(e) => e.stopPropagation()}
        style={{
          boxShadow: `0 20px 60px rgba(0,0,0,0.9), 0 0 30px ${accentColor}20`,
        }}
      >
        {/* Header Banner */}
        <div 
          className="relative px-6 pt-6 pb-4 border-b border-white/10 flex items-start justify-between"
          style={{
            background: `radial-gradient(ellipse at top left, ${accentColor}20, transparent 70%)`,
          }}
        >
          <div className="flex items-center gap-3">
            <div 
              className="w-11 h-11 rounded-xl flex items-center justify-center shrink-0 border shadow-lg"
              style={{
                backgroundColor: `${accentColor}20`,
                borderColor: `${accentColor}50`,
                color: accentColor,
              }}
            >
              <Sparkles className="w-5 h-5" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span 
                  className="px-2 py-0.5 rounded text-[10px] font-sans font-semibold tracking-wide border"
                  style={{
                    backgroundColor: `${accentColor}25`,
                    color: accentColor,
                    borderColor: `${accentColor}60`,
                  }}
                >
                  {isVi ? 'Bản cập nhật mới' : "What's New"}
                </span>
                <span className="text-xs font-sans font-semibold text-zinc-400">v{version}</span>
              </div>
              <h2 className="text-lg font-bold tracking-tight text-white mt-0.5">
                {isVi ? `Có gì mới trong Spytify ${version}?` : `Welcome to Spytify ${version}`}
              </h2>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            className="w-8 h-8 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
            title={isVi ? 'Đóng' : 'Close'}
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Features Scrollable Body */}
        <div className="p-5 overflow-y-auto space-y-3 custom-scrollbar flex-1">
          {features.map((f, i) => (
            <div 
              key={i}
              className="p-3.5 rounded-xl bg-white/[0.03] hover:bg-white/[0.05] border border-white/[0.08] transition-colors flex items-start gap-3.5 group"
            >
              <div className="p-2.5 rounded-xl bg-black/40 border border-white/[0.08] shrink-0">
                {f.icon}
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center flex-wrap gap-2 mb-1">
                  <h4 className="text-[13px] font-semibold text-white tracking-tight">{f.title}</h4>
                  <span className="text-[10px] font-sans font-medium px-1.5 py-0.5 rounded-md bg-white/[0.07] text-zinc-300">
                    {f.tag}
                  </span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed font-sans">{f.desc}</p>
              </div>
            </div>
          ))}
        </div>

        {/* Footer Actions */}
        <div className="px-5 py-4 border-t border-white/10 bg-[#07070c] flex items-center justify-between">
          <div className="flex items-center gap-1.5 text-xs text-zinc-500 font-sans">
            <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
            <span>{isVi ? 'Đã cài đặt thành công' : 'Successfully Installed'}</span>
          </div>

          <button
            type="button"
            onClick={onClose}
            style={{
              backgroundColor: accentColor,
              boxShadow: `0 0 16px ${accentColor}40`,
            }}
            className="px-5 py-2 rounded-xl text-xs font-bold text-white hover:scale-105 active:scale-95 transition-all cursor-pointer"
          >
            {isVi ? 'Bắt đầu trải nghiệm' : 'Got it, let’s go!'}
          </button>
        </div>
      </div>
    </div>
  );
};
