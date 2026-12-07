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
      tag: isVi ? 'Tìm kiếm & Phát nhạc • Đa nguồn 48 bài' : 'Multi-Source Search & Playback',
      title: isVi ? 'Tìm kiếm dọc 48 bài, lọc tick nguồn & sửa lỗi SoundCloud/Audius' : 'Vertical Search List, Source Ticks & SoundCloud/Audius Fixes',
      desc: isVi
        ? 'Trộn xen kẽ YouTube, SoundCloud và Audius tới 48 kết quả dạng danh sách dọc kèm bộ lọc tick nguồn vào hàng đợi; sửa triệt để lỗi thanh phát đứng ở 0:00 trên SoundCloud và tự động vượt CORS/fallback khi phát Audius.'
        : 'Displays up to 48 interleaved YouTube, SoundCloud, and Audius results in a vertical list with tick-box source queue filters, plus fixes for SoundCloud sync and Audius fallback playback.',
    },
    {
      icon: <Layout className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Cửa sổ YouTube & Quick EQ' : '4-Corner YouTube & Quick EQ',
      title: isVi ? 'Kéo thả YouTube MV 4 góc & chỉnh nhanh Bass/Mid/Treble' : '4-Corner Draggable YouTube Window & Instant 3-Band EQ',
      desc: isVi
        ? 'Kéo thả hoặc chọn nhanh 4 góc cho cửa sổ video YouTube nổi trên desktop, kèm nút bấm trực tiếp BASS / MID / TREBLE trên thanh Visualizer để chỉnh EQ ngay lập tức.'
        : 'Drag or snap the floating desktop YouTube MV window to any of the 4 screen corners, and adjust BASS / MID / TREBLE directly from the Visualizer bar.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Spy Jam • Screen Share & Watch Party' : 'Spy Jam • Minimize-to-Grid & Media',
      title: isVi ? 'Thu nhỏ màn hình share kiểu Discord & đồng bộ ảnh Cloud' : 'Discord-Style Minimize-to-Grid & Normalized Cloud Images',
      desc: isVi
        ? 'Thu nhỏ Screen Share hoặc Watch Party (1 host) ngang hàng với thẻ phòng thoại để chuyển xem nhanh, đồng thời chuẩn hóa ảnh đại diện, banner và ảnh chat để đồng bộ mượt mà và tải về 1 chạm.'
        : 'Minimize Screen Share or single-host Watch Party into the voice grid for quick switching, plus normalized avatar/banner/chat images with 1-click download.',
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Song ngữ & Giao diện • UI Pro Max' : 'i18n Sync & UI Pro Max',
      title: isVi ? 'Đồng bộ toàn bộ tiếng Việt / Anh & chuẩn hóa Obsidian Studio' : 'Full Language Synchronization & Obsidian Studio Polish',
      desc: isVi
        ? 'Hoàn thiện đồng bộ ngôn ngữ trong Cài đặt, Phòng thoại/Video, Bảo mật tài khoản, Thông tin máy chủ và tinh gọn thanh tiêu đề + form tạo kênh theo phong cách Obsidian Studio.'
        : 'Synchronized Vietnamese/English translations across settings, voice/video modals, security dialogs, and server headers with crisp Obsidian Studio UI polish.',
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
