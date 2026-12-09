import React from 'react';
import { Snowflake, Cloud, Globe, Paperclip, X, CheckCircle2, Sparkles } from 'lucide-react';
import { LanguageCode } from '../locales/i18n';
import { getContrastTextColor } from '../utils/trackUtils';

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
      icon: <Snowflake className="w-5 h-5 text-sky-400" />,
      tag: isVi ? 'Christmas Edition • Giao diện Noel' : 'Christmas Edition • Holiday Theme',
      title: isVi ? 'Giao diện Đêm Noel, tuyết đọng & nút Tan tuyết' : 'Silent Night Theme, Snowdrifts & Melt Toggle',
      desc: isVi
        ? 'Áp dụng bảng màu Đêm Noel đồng bộ cả Spy Jam, hiệu ứng tuyết rơi đọng vũng trên TrackTable/PlayerBar, tan tuyết khi thu thanh và tùy chọn bật/tắt Tan tuyết.'
        : 'Midnight Evergreen Christmas palette across the entire app including Spy Jam, TrackTable/PlayerBar snowdrifts, collapse snow-melt cascade, and a dedicated Snow Melt toggle.',
    },
    {
      icon: <Cloud className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Hiệu năng • Cloudflare R2 ($0 Egress)' : 'Performance • Cloudflare R2 ($0 Egress)',
      title: isVi ? 'Lưu ảnh lên Cloudflare R2 & tối ưu băng thông' : 'Cloudflare R2 Media Storage & Egress Cut',
      desc: isVi
        ? 'Ảnh chat, DM, avatar, banner và icon server được lưu thẳng trên Cloudflare R2 kèm cache hồ sơ thông minh, giúp giảm mạnh băng thông Supabase.'
        : 'Chat, DM, avatar, banner, and server icons now upload to CDN-cached Cloudflare R2 alongside incremental profile caching to drastically cut database egress.',
    },
    {
      icon: <Globe className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Đa ngôn ngữ • Hồ sơ gọn đẹp' : '5 Languages • Profile Studio',
      title: isVi ? 'Đồng bộ 5 ngôn ngữ & thiết kế lại thẻ Hồ sơ' : 'Full 5-Language Sync & Redesigned Profile Card',
      desc: isVi
        ? 'Hoàn thiện 5 ngôn ngữ (Việt, Anh, Nhật, Trung, Hàn) toàn app; gộp Cắt/Xóa ảnh vào popup Chỉnh sửa gọn gàng với lựa chọn Avatar chữ hoặc ảnh Google.'
        : 'Synchronizes Vietnamese, English, Japanese, Chinese, and Korean across settings & Spy Jam, plus a clean Profile Hero with unified Edit Media modal.',
    },
    {
      icon: <Paperclip className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Spy Jam • Tiện ích & Nhạc chuông' : 'Spy Jam • Attachments & Ringtone',
      title: isVi ? 'Gửi tệp trong DM, nhạc chuông mới & menu 3 chấm' : 'DM File Sharing, Call Ringtone & Bot Menu',
      desc: isVi
        ? 'Hỗ trợ đính kèm tệp trong tin nhắn riêng DM, nhạc chuông cuộc gọi mới và gom thao tác Tùy biến/Xóa bot vào menu 3 chấm gọn mắt.'
        : 'Adds direct file attachments in DM chat, a custom incoming call ringtone, and unified 3-dots management actions for members and music bots.',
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
              color: getContrastTextColor(accentColor),
              boxShadow: `0 0 16px ${accentColor}40`,
            }}
            className="px-5 py-2 rounded-xl text-xs font-bold hover:scale-105 active:scale-95 transition-all cursor-pointer"
          >
            {isVi ? 'Bắt đầu trải nghiệm' : 'Got it, let’s go!'}
          </button>
        </div>
      </div>
    </div>
  );
};
