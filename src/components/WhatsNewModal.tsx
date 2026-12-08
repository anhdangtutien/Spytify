import React from 'react';
import { Link2, Crop, Disc, Volume2, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      icon: <Link2 className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'SoundCloud • YouTube 1000+' : 'SoundCloud • YouTube 1000+',
      title: isVi ? 'Nhập Album SoundCloud & Nâng YouTube lên 1.000 bài' : 'SoundCloud Album Import & 1,000-Track YouTube',
      desc: isVi
        ? 'Dán link SoundCloud Playlist/Set, Likes, Artist hoặc link rút gọn (on.soundcloud.com) để lưu thẳng tới 500 bài phát trực tiếp; sửa phân trang YouTube hỗ trợ playlist dài lên tới 1.000 bài.'
        : 'Paste SoundCloud Playlists/Sets, Likes, Artist pages, or shortlinks (on.soundcloud.com) to import up to 500 native tracks directly, plus fixed YouTube pagination supporting up to 1,000 songs.',
    },
    {
      icon: <Crop className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'Profile Cropper • Pan & Zoom' : 'Profile Cropper • Pan & Zoom',
      title: isVi ? 'Chế độ Cắt & Thu phóng Avatar / Banner Hồ sơ' : 'Interactive Avatar & Banner Crop / Zoom Mode',
      desc: isVi
        ? 'Kéo căn chỉnh vị trí và phóng to/thu nhỏ (100%–300%) trực tiếp ngay khi đổi ảnh đại diện hoặc ảnh nền trong Spy Jam và Cài đặt Hồ sơ, xuất ảnh siêu nét chuẩn tỉ lệ.'
        : 'Drag to reposition and zoom (100%–300%) directly when updating your Avatar or Banner in both Spy Jam Profile Editor and Settings, exporting crisp ratio-locked images.',
    },
    {
      icon: <Disc className="w-5 h-5 text-fuchsia-400" />,
      tag: isVi ? '1:1 Cover Lock • Vinyl UI' : '1:1 Cover Lock • Vinyl UI',
      title: isVi ? 'Chuẩn hóa tỉ lệ hình ảnh 1:1 toàn ứng dụng' : 'Strict 1:1 Image Aspect Ratios Across Views',
      desc: isVi
        ? 'Khóa cứng tỉ lệ vuông 1:1 cho toàn bộ bìa Album, đĩa than 3 tầng, trang Chủ và AI Mix để ảnh dọc hoặc ảnh siêu rộng không còn làm lệch/biến dạng khung thẻ.'
        : 'Locks strict 1:1 square frames across Albums, 3-layer spinning Vinyl discs, Home Trending, and AI Mix so portrait or ultrawide artwork never stretches or distorts cards.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Smooth Seekbar • Playback' : 'Smooth Seekbar • Playback',
      title: isVi ? 'Thanh thời gian (Timeline) chuyển bài mượt, không nháy' : 'Flicker-Free Timeline Transitions on Track Switch',
      desc: isVi
        ? 'Loại bỏ hoàn toàn hiện tượng giật, quét ngược hoặc nháy trạng thái đang tải khi chuyển bài YouTube, SoundCloud, Audius và nhạc cục bộ nhờ lọc gói thời gian cũ.'
        : 'Eliminates progress bar sweeps, stale timestamp jumps, and buffering flashes when switching between YouTube, SoundCloud, Audius, and local audio tracks.',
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
