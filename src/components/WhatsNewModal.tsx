import React from 'react';
import { Sun, Users, Image as ImageIcon, Repeat, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      icon: <Sun className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Soft Light Mode • Eye Comfort' : 'Soft Light Mode • Eye Comfort',
      title: isVi ? 'Chế độ sáng tông kem dịu mắt & sửa tương phản toàn App' : 'Soft Warm Light Mode & App-Wide Contrast Fix',
      desc: isVi
        ? 'Chuyển sang bảng màu trắng kem dịu mắt (#ece9e2 / #f4f2ec), khắc phục triệt để lỗi trùng màu chữ ở chế độ sáng và giữ chữ trắng rõ nét trên mọi nút tối, badge và vùng media.'
        : 'Introduces a soothing warm off-white palette (#ece9e2 / #f4f2ec), fixing washed-out labels and keeping crisp white text across dark buttons, badges, and media overlays.',
    },
    {
      icon: <Users className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Spy Jam • Cộng đồng chính thức' : 'Spy Jam • Official Community',
      title: isVi ? 'Máy chủ Cộng đồng Spytify mặc định cho mọi tài khoản' : 'Official Spytify Community Server in Spy Jam',
      desc: isVi
        ? 'Tất cả người dùng (mới & cũ) đều được thêm vào Cộng đồng Spytify với lời cảm ơn chân thành, kênh giao lưu, chia sẻ nhạc và có thể tự do rời máy chủ bất cứ lúc nào.'
        : 'All new and existing accounts join Cộng đồng Spytify automatically with a sincere thank-you message, music/chat channels, and freedom to leave permanently anytime.',
    },
    {
      icon: <ImageIcon className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'Chat Ctrl+V • Image Paste' : 'Chat Ctrl+V • Image Paste',
      title: isVi ? 'Dán ảnh (Ctrl+V) trực tiếp vào khung chat Server & DM' : 'Copy-Paste Images Directly into Server & DM Chat',
      desc: isVi
        ? 'Hỗ trợ dán ảnh chụp màn hình hoặc file ảnh từ clipboard trực tiếp vào ô nhập tin nhắn trong phòng chat máy chủ và tin nhắn riêng (DM), tự động nén mượt trước khi gửi.'
        : 'Paste screenshots or copied image files directly into Spy Jam server chat and DM inputs with automatic resizing and compression before sending.',
    },
    {
      icon: <Repeat className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Repeat-One Crossfade • Cloud Sync' : 'Repeat-One Crossfade • Cloud Sync',
      title: isVi ? 'Crossfade 12s khi Lặp bài & đồng bộ xóa Album đa thiết bị' : 'Parallel Repeat-One Crossfade & Multi-Device Album Sync',
      desc: isVi
        ? 'Bật lặp lại 1 bài giờ chạy song song 2 kênh hòa âm mượt 12s thay vì cắt ngang, đồng thời khóa chặt đồng bộ xóa Album đa thiết bị tránh hồi sinh album cũ.'
        : 'Repeat-One now launches seamless dual-channel equal-power crossfades instead of cutting off abruptly, plus authoritative tombstone sync prevents deleted albums from resurrecting.',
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
