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
      icon: <Volume2 className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Trình phát • Zero-Stutter 12s' : 'Playback • Zero-Stutter 12s',
      title: isVi ? 'Kiểm tra trước nguồn phát trong tối đa 12s chuyển bài mượt' : 'Pre-Crossfade 12s Embed Check for Seamless Transitions',
      desc: isVi
        ? 'Tự động quét và kiểm tra khả năng nhúng bài kế tiếp qua Rust Innertube ngay trong cửa sổ chuẩn bị trước crossfade (tối đa 12s) để tìm và nạp sẵn nguồn thay thế kịp lúc, hạn chế tối đa tình trạng khựng hay ngắt mạch.'
        : 'Automatically verifies the upcoming track via Rust Innertube before crossfade begins (up to 12s runway), resolving and preloading unblocked alternatives in time for smooth, stutter-free transitions.',
    },
    {
      icon: <Tv className="w-5 h-5 text-cyan-400" />,
      tag: 'YT STREAM • Fallback Video',
      title: isVi ? 'Mở popup video YouTube cho cả nguồn phát thay thế' : 'Verified YouTube Video Popup for Fallback Sources',
      desc: isVi
        ? 'Khi bài gốc bị chặn và tự động chuyển sang nguồn thay thế, bấm YT STREAM sẽ kiểm tra và mở thẳng cửa sổ popup video của nguồn thay thế đang phát trong khi vẫn giữ âm thanh mượt mà.'
        : 'When a blocked track switches to an unblocked fallback source, toggling YT STREAM verifies and opens the active fallback video in the YouTube popup while keeping audio playback uninterrupted.',
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Giao diện • Pro UI Max' : 'Design • Pro UI Max',
      title: isVi ? 'Đồng bộ Pro UI Max cho toàn bộ popup tạo, sửa và xóa' : 'App-Wide Pro UI Max Unslop Across All Modals',
      desc: isVi
        ? 'Thiết kế lại sạch sẽ toàn bộ các hộp thoại bị bỏ sót: tạo máy chủ 3 bước, tạo/sửa Bot, sửa đài phát, tạo/xóa Album, hộp thoại xác nhận nguy hiểm, thiết lập/đổi mật khẩu 2FA và popup cập nhật ứng dụng.'
        : 'Redesigned every remaining create, edit, and delete dialog across Community (Server wizard, Music Bot, Stations), Albums, 2FA security, confirmation prompts, and Auto-Update with crisp dark/light parity.',
    },
    {
      icon: <Layout className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Spy Jam • Settings & Share' : 'Spy Jam • Settings & Share',
      title: isVi ? 'Watch Party, chia sẻ màn hình tinh gọn & Settings kiểu Discord' : 'Watch Party, Compact Screen Share & Discord Settings',
      desc: isVi
        ? 'Tiếp tục hoàn thiện phòng xem YouTube chung đồng bộ LiveKit, khung chia sẻ màn hình thu gọn avatar và toàn bộ Settings dạng cuộn scroll-spy với tốc độ phản hồi mượt mà.'
        : 'Includes synced LiveKit YouTube Watch Party, streamlined screen sharing layout, and scrollable Discord-style Settings with live scroll-spy navigation.',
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
