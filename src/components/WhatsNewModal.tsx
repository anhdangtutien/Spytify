import React from 'react';
import { Link2, Disc, Compass, Volume2, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      tag: isVi ? 'Album Importer • YouTube & Spotify' : 'Album Importer • YouTube & Spotify',
      title: isVi ? 'Nhập Album trực tiếp từ YouTube & Spotify' : 'Import Albums from YouTube & Spotify',
      desc: isVi
        ? 'Dán link YouTube / YouTube Music Playlist hoặc Spotify Playlist/Album công khai không cần đăng nhập; tự đọc ảnh bìa, danh sách bài và tự động ghép nguồn phát song song 4 luồng kèm thanh tiến độ.'
        : 'Paste any YouTube / YouTube Music playlist or public Spotify playlist/album URL with no login required; fetches artwork, tracklists, and matches audio sources across 4 parallel workers.',
    },
    {
      icon: <Disc className="w-5 h-5 text-fuchsia-400" />,
      tag: isVi ? 'Album UI • Đĩa than xoay 3 tầng' : 'Album UI • Spinning Vinyl Covers',
      title: isVi ? 'Giao diện Album kiểu Spotify & Đĩa than xoay 3 tầng' : 'Spotify-Style Albums & Spinning 3-Layer Vinyl',
      desc: isVi
        ? 'Thiết kế lại trang chi tiết Album tinh gọn phủ nền mờ theo ảnh bìa; bìa vuông ở danh sách Album khi rê chuột bung 3 lớp vỏ đĩa và nhô đĩa than in bìa đĩa xoay liên tục kèm tick xanh tải Lossless.'
        : 'Redesigned Album detail pages with ambient cover backdrops; hovering any square album cover fans out 3 vinyl sleeves with a continuously spinning picture-label disc and Lossless download ticks.',
    },
    {
      icon: <Compass className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'Interactive Tour • Smart DJ' : 'Interactive Tour • Smart DJ',
      title: isVi ? 'Hướng dẫn tương tác Spytify & Spy Jam (12 bước)' : '12-Step Interactive Walkthrough & Smart DJ',
      desc: isVi
        ? 'Hướng dẫn spotlight 12 bước xuyên suốt từ Trang chủ, Tìm kiếm, Hàng đợi (chuyển trực tiếp chế độ Smart DJ FRESH/MIX/Tắt), Album đến Spy Jam; luôn có nút Bỏ qua, tự hiện sau mỗi bản cập nhật và tùy chỉnh trong Cài đặt.'
        : '12-step spotlight tour across Home, Search, Queue (with live Smart DJ FRESH/MIX/Off switching), Albums, and Spy Jam; always shows a Skip button, auto-runs after each update, and toggles in Settings.',
    },
    {
      icon: <Volume2 className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Hàng đợi • Kiểu chữ • Bộ cài' : 'Queue • Typography • Installer',
      title: isVi ? 'Listen Along thông minh, Kéo-thả Hàng đợi & Bộ cài mới' : 'Smart Listen Along, Queue Drag & NSIS Logo',
      desc: isVi
        ? 'Tự tìm bản phát online khi nghe cùng bạn bè đang mở file local/lossless, thêm nút Phát tiếp theo/Thêm hàng đợi trong Tìm kiếm, sửa kéo-thả hàng đợi trên Desktop, chuẩn hóa font chữ nhỏ (tabular-nums) và cập nhật logo chuẩn cho file cài đặt Windows NSIS.'
        : 'Automatically resolves online streams when listening along to friends’ local tracks, adds Play Next/Add to Queue in Search, fixes Desktop pointer queue drag, unifies tabular-nums typography, and updates the Windows NSIS installer icon.',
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
