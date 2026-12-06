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
      icon: <ShieldCheck className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Spy Jam • Cloud-First' : 'Spy Jam • Cloud-First',
      title: isVi ? 'Chống tin nhắn zombie & Giữ danh sách DM vĩnh viễn' : 'Zero Zombie Messages & Persistent DM Threads',
      desc: isVi
        ? 'Supabase là nguồn chuẩn duy nhất giúp xóa sạch tin nhắn cũ/đã thu hồi khi tải lại và tự động giữ những người bạn từng nhắn tin DM qua nhiều thiết bị.'
        : 'Authoritative 1-way Cloud reconciliation eliminates zombie messages across reloads and keeps everyone you have ever messaged in your DM sidebar across devices.',
    },
    {
      icon: <Radio className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'Voice • LiveKit Data' : 'Voice • LiveKit Data',
      title: isVi ? 'Đồng bộ Voice siêu mượt qua LiveKit Data Channels' : 'Low-Latency Voice Sync via LiveKit Data Channels',
      desc: isVi
        ? 'Chuyển trạng thái nói/mic, heartbeat phòng thoại và đồng bộ giây phát nhạc Bot sang LiveKit Data Channels để giảm tải Supabase Realtime và tăng độ ổn định.'
        : 'Offloaded speaking indicators, mic mute state, voice heartbeats, and periodic bot playback sync onto LiveKit Data Channels for lower latency and lighter Supabase usage.',
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Rythm Bot • Spy Jam Web' : 'Rythm Bot • Web App',
      title: isVi ? 'Đồng nhất quyền Bot Rythm & Nghe nhạc Bot trên Web' : 'Unified Rythm Controls & Spy Jam Web Bot Audio',
      desc: isVi
        ? 'Bot luôn hiển thị trong server, mọi vai trò Thành viên / Mod / Chủ đều dùng chung menu Skip, Dừng, Hàng đợi, Kick/Mời bot và hỗ trợ nghe trực tiếp, thêm Album trên Spy Jam Web.'
        : 'Ensured Rythm & custom bots always appear in servers with unified Member/Mod/Owner controls, plus direct bot audio streaming, album saving & mobile-friendly Voice bar on Spy Jam Web.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Trình phát • Ổn định' : 'Playback • Stability',
      title: isVi ? 'Khắc phục đứng nhạc giây cuối & khựng khi chuyển bài' : 'Fixed End-of-Track Freeze & Transition Stalls',
      desc: isVi
        ? 'Xử lý triệt để lỗi nhạc dừng ở giây cuối (4:17 / 4:18), loại bỏ độ trễ ~10s trước khi tự chuyển bài tiếp theo và chống nhảy bài kép.'
        : 'Resolved end-of-track freezes, eliminated 10s stalls before auto-advancing, and added per-session deduplication to prevent duplicate track skips.',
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
