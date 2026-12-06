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
      icon: <Tv className="w-5 h-5 text-cyan-400" />,
      tag: 'Spy Jam • Watch & Share',
      title: isVi ? 'YouTube Watch Party & Chia sẻ màn hình tinh gọn' : 'YouTube Watch Party & Streamlined Screen Sharing',
      desc: isVi
        ? 'Xem YouTube chung đồng bộ qua LiveKit ngay trong phòng thoại và DM 1-1. Chia sẻ màn hình mở thẳng bộ chọn nguồn hệ thống, tự thu gọn khung avatar thành dải chip và giữ thanh điều khiển 1 hàng không rớt dòng.'
        : 'Watch YouTube together synced via LiveKit in voice rooms and 1-on-1 DMs. Screen sharing opens the native picker directly, collapses avatars into compact chips, and keeps the voice dock on a single row.',
    },
    {
      icon: <Layout className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Cài đặt • Discord Scroll' : 'Settings • Scroll-Spy',
      title: isVi ? 'Cài đặt dạng cuộn kiểu Discord & Tách riêng Voice' : 'Discord-Style Scrollable Settings & Dedicated Voice Config',
      desc: isVi
        ? 'Thiết kế lại toàn bộ Settings Spytify và Cài đặt Thoại & Video trong Spy Jam sang dạng cuộn mượt kèm scroll-spy tự đồng bộ mục đang xem; tách cài đặt Mic/Loa/Share về riêng Spy Jam.'
        : 'Redesigned main Settings and Spy Jam Voice & Video Settings into smooth scrollable pages with live scroll-spy highlighting, keeping Voice & Screen Share settings dedicated to Spy Jam.',
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Giao diện • Pro UI Max' : 'Design • Pro UI Max',
      title: isVi ? 'Đại tu giao diện Pro UI Max toàn ứng dụng' : 'App-Wide Pro UI Max Redesign',
      desc: isVi
        ? 'Nâng cấp đồng bộ màn hình Đăng nhập, Top 10 Thịnh hành, Artist Album Mix, menu thành viên và thanh tìm kiếm mở rộng — loại bỏ hiệu ứng neon rối mắt và tối ưu hiển thị cửa sổ hẹp.'
        : 'Refined Login modal, Top 10 Trending, Artist Album Mix, member menus, and wider search bar with clean dark/light surfaces, removing visual clutter and fixing narrow-window clipping.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Trình phát • 10h+ & YT Stream' : 'Playback • 10h+ & Sync',
      title: isVi ? 'Hỗ trợ nhạc dài 10+ giờ & Đồng bộ video nguồn thay thế' : '10h+ Long Tracks & Fallback YT Stream Sync',
      desc: isVi
        ? 'Mở rộng tìm kiếm và hiển thị thời lượng cho nhạc Lofi/Ambient/Mix trên 10 tiếng, đồng thời bấm YT STREAM sẽ mở đúng video của nguồn thay thế khi bài gốc bị chặn, kèm kiểm tra độ mạnh mật khẩu mới.'
        : 'Extended search filters and duration formatting for 10h+ ambient/lofi mixes, fixed YT STREAM to open the active fallback video seamlessly, and added password strength validation.',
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
