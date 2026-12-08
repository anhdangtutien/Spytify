import React from 'react';
import { MailCheck, ShieldCheck, CheckCheck, Crop, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      icon: <MailCheck className="w-5 h-5 text-cyan-400" />,
      tag: isVi ? 'OTP Email thực • Bảo mật' : 'Real Email OTP • Security',
      title: isVi ? 'Khôi phục mật khẩu bằng mã OTP gửi qua Email' : 'Password Reset via Verified Email OTP',
      desc: isVi
        ? 'Xác thực đổi mật khẩu trực tiếp qua mã OTP gửi về email (Supabase + Resend SMTP), hỗ trợ gửi lại mã và chuyển nhanh từ 2FA sang Email.'
        : 'Reset your password using real verification codes delivered to your email, with quick resend and direct 2FA-to-Email fallback.',
    },
    {
      icon: <CheckCheck className="w-5 h-5 text-emerald-400" />,
      tag: isVi ? 'Spy Jam • Cross-Device Sync' : 'Spy Jam • Cross-Device Sync',
      title: isVi ? 'Đồng bộ trạng thái đã đọc DM & Server đa thiết bị' : 'Cross-Device Read-State Sync for DM & Servers',
      desc: isVi
        ? 'Trạng thái đã đọc tin nhắn riêng và kênh máy chủ được đồng bộ tức thì qua Cloud & Realtime, không còn hiện thông báo chưa đọc cũ khi đăng nhập thiết bị mới.'
        : 'Direct message and server channel read watermarks now sync via Cloud & Realtime so already-read messages stay read on other devices.',
    },
    {
      icon: <ShieldCheck className="w-5 h-5 text-rose-400" />,
      tag: isVi ? 'Tài khoản • Quyền riêng tư' : 'Account • Privacy Controls',
      title: isVi ? 'Điều khoản tài khoản, Tạm dừng & Xóa tài khoản' : 'Account Terms, Pause & Permanent Deletion',
      desc: isVi
        ? 'Bổ sung Điều khoản sử dụng minh bạch khi tạo tài khoản cùng tùy chọn Tạm dừng tài khoản hoặc Xóa vĩnh viễn ngay trong phần Cài đặt.'
        : 'Adds clear Account Terms during registration plus Pause Account and Permanent Account Deletion options inside Settings.',
    },
    {
      icon: <Crop className="w-5 h-5 text-amber-400" />,
      tag: isVi ? 'UI Polish • Khắc phục Cropper' : 'UI Polish • Cropper Fix',
      title: isVi ? 'Sửa khung crop ảnh, làm gọn Spy Jam & đồng bộ theme' : 'Fixed Avatar Cropper, Cleaner Spy Jam & Theme Sync',
      desc: isVi
        ? 'Khắc phục triệt để lỗi méo khung cắt ảnh đại diện/ảnh bìa, tinh gọn màn hình đăng nhập Spy Jam, đồng bộ màu hover logo Spytify theo theme và bỏ nhãn 320k thừa.'
        : 'Fixes avatar/banner cropper distortion, streamlines the Spy Jam login card, syncs Spytify hover accent with your theme, and removes redundant 320k badges.',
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
