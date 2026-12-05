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
      icon: <ShieldCheck className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'Tài khoản • Bảo mật' : 'Auth • Security',
      title: isVi ? 'Đăng nhập 2 Tab & Đồng bộ Avatar Google' : 'Dual-Tab Sign In & Google Avatar Sync',
      desc: isVi
        ? 'Chia 2 tab Tài khoản trên máy (bảo mật riêng tư bắt buộc nhập mật khẩu nếu chưa lưu) & Tài khoản khác (Google ở trên + Username/Mật khẩu). Bắt buộc tạo Username & Mật khẩu, hỗ trợ xem/đổi mật khẩu qua Google và tự lấy Avatar Google.'
        : 'Two dedicated tabs for Saved Accounts (enforcing password entry unless saved) and Other Account (Google on top + Username/Password), mandatory credential setup, Google-verified password view/reset, and auto Google avatar sync.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Âm thanh • Smart DJ' : 'Audio • Smart DJ',
      title: isVi ? 'Âm lượng 200 mức mượt & Chuyển bài Chéo thông minh' : '200-Step Volume Scaling & Seamless Crossfade',
      desc: isVi
        ? 'Tinh chỉnh âm lượng mịn ở mức nhỏ, tự kiểm tra ngầm bài bị chặn để đổi nguồn trước khi crossfade, thêm nút DJ: Mới / Mix / Tắt ngay trên thanh phát & bảng nhạc, và hỗ trợ tìm bài bằng link YouTube, SoundCloud, Audius.'
        : 'Perceptual 200-step volume curve at low levels, silent pre-validation before crossfading blocked tracks, quick DJ mode pill on PlayerBar & TrackTable, and direct URL search for YouTube, SoundCloud & Audius.',
    },
    {
      icon: <Radio className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Spy Jam • Phòng thoại' : 'Spy Jam • Voice',
      title: isVi ? 'Bot phát Album /pa, Mic từng người & Tắt hẳn Camera' : '/pa Album Bot, Per-User Voice & Webcam Release',
      desc: isVi
        ? 'Thêm lệnh /pa chọn & phát trọn Album cá nhân, đồng bộ hàng đợi khi nghe chung theo Album thành viên, chỉnh âm lượng/mute từng người trong phòng thoại, ngắt hẳn phần cứng webcam khi tắt cam và lọc sạch máy chủ trùng/lạ.'
        : 'Added /pa command to pick and play personal albums, member-album synced listening queues, per-participant voice volume/mute, instant webcam hardware shutdown, and cleaner server list loading.',
    },
    {
      icon: <Layout className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Giao diện • Remote' : 'UI • Remote',
      title: isVi ? 'Sửa đè Ghim, Khóa kích thước & Chế độ Remote' : 'Mini Bar Fix, Window Guard & Remote Mode',
      desc: isVi
        ? 'Dàn lại thanh Ghim Mini Player (500x80px) không đè nút, khóa kích thước tối thiểu cửa sổ chính (1040x640px), và chuyển Connect sang chế độ Remote thuần (điện thoại nghe qua Bot Spy Jam).'
        : 'Redesigned the floating Mini Bar (500x80px) into a collision-free layout, enforced a 1040x640px minimum window size, and streamlined Connect into dedicated Remote mode (mobile listens via Spy Jam Bot).',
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
