import React from 'react';
import { ShieldCheck, Volume2, Radio, Layout, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Thương hiệu • Giao diện' : 'Brand • Icon',
      title: isVi ? 'Logo Spytify & Spy Jam mới đồng bộ toàn hệ thống' : 'Refreshed Spytify & Spy Jam Brand Icons',
      desc: isVi
        ? 'Cập nhật bộ nhận diện SPYTIFY bo góc bạc + biểu tượng điệp viên crimson mới cho icon app (.exe/.dmg), Taskbar, màn hình khởi động và hộp thoại đăng nhập.'
        : 'Updated the crisp rounded silver & crimson SPYTIFY app icon across the Desktop installer (.exe/.dmg), Taskbar/Dock, Splash Screen, and Auth Modal.',
    },
    {
      icon: <Radio className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'Spy Jam • Đa thiết bị' : 'Spy Jam • Voice Sync',
      title: isVi ? 'Đồng bộ phòng thoại Web ↔ Desktop & Nhãn thiết bị' : 'Cross-Device Voice Presence (Web ↔ PC)',
      desc: isVi
        ? 'Dùng chung 1 tài khoản trên Web và Desktop vẫn nhìn thấy nhau đang ở trong phòng thoại kèm nhãn Web / PC rõ ràng và hỗ trợ chuyển cuộc gọi mượt.'
        : 'See your active voice presence across Web and Desktop under the same account with clear Web / PC badges and seamless voice session handoff.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Hiệu năng • Tối ưu RAM' : 'Performance • Memory',
      title: isVi ? 'Tách code Lazy 30s & Tự giải phóng tiến trình ẩn' : 'Code-Splitting, 30s Idle Unmount & Lean RAM',
      desc: isVi
        ? 'Tải riêng từng màn hình/modal theo nhu cầu, tự giải phóng Spy Jam sau 30 giây nếu không gọi thoại và tự hủy iframe YouTube nhàn rỗi để giữ mức RAM nhẹ hơn.'
        : 'Lazy-loaded heavy views & modals, automatic 30s idle Community unmount when not in a voice call, and immediate teardown of unused YouTube iframes.',
    },
    {
      icon: <ShieldCheck className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Thông báo • Chế độ Ghim' : 'Alerts • Mini Bar',
      title: isVi ? 'Popup góc, Badge đỏ & Dynamic Island trên thanh Ghim' : 'Corner Alerts, Red Badge & Dynamic Island Mini Bar',
      desc: isVi
        ? 'Listener nền siêu nhẹ vẫn nhận lời mời thoại, DM, @tag, kết bạn ngay cả khi Spy Jam đang ngủ — hiện thông báo góc ở cửa sổ chính hoặc Dynamic Island ngay trên thanh Ghim 500×80px.'
        : 'Lightweight background listener keeps delivering voice invites, DMs, mentions & friend requests even while Spy Jam sleeps — via corner popups, Sidebar badges, or Dynamic Island Mini Bar.',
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
              <Sparkles className="w-6 h-6 animate-pulse" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span 
                  className="px-2 py-0.5 rounded text-[10px] font-mono font-bold uppercase tracking-wider border"
                  style={{
                    backgroundColor: `${accentColor}25`,
                    color: accentColor,
                    borderColor: `${accentColor}60`,
                  }}
                >
                  {isVi ? 'Bản cập nhật mới' : "What's New"}
                </span>
                <span className="text-xs font-mono font-bold text-zinc-400">v{version}</span>
              </div>
              <h2 className="text-lg font-black tracking-tight text-white mt-0.5">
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
        <div className="p-5 overflow-y-auto space-y-3.5 custom-scrollbar flex-1">
          {features.map((f, i) => (
            <div 
              key={i}
              className="p-3.5 rounded-xl bg-white/[0.03] hover:bg-white/[0.06] border border-white/10 transition-all flex items-start gap-3.5 group"
            >
              <div className="p-2.5 rounded-xl bg-black/40 border border-white/10 shrink-0 group-hover:scale-105 transition-transform">
                {f.icon}
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2 mb-1">
                  <h4 className="text-xs font-bold text-white tracking-tight">{f.title}</h4>
                  <span className="text-[9px] font-mono font-semibold px-1.5 py-0.2 rounded bg-white/10 text-zinc-300">
                    {f.tag}
                  </span>
                </div>
                <p className="text-[11px] text-zinc-400 leading-relaxed font-sans">{f.desc}</p>
              </div>
            </div>
          ))}
        </div>

        {/* Footer Actions */}
        <div className="px-5 py-4 border-t border-white/10 bg-[#07070c] flex items-center justify-between">
          <div className="flex items-center gap-1.5 text-[11px] text-zinc-500 font-mono">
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
