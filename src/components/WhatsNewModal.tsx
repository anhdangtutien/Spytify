import React from 'react';
import { PhoneCall, Clock, Radio, Globe, X, CheckCircle2, Sparkles } from 'lucide-react';
import { LanguageCode, pickLang } from '../locales/i18n';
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
      icon: <PhoneCall className="w-5 h-5 text-emerald-400" />,
      tag: pickLang(language, {
        vi: 'Gọi riêng 1-1 • Kiểu Discord',
        en: 'Private Call • Discord Style',
        ja: '個別通話 • Discordスタイル',
        zh: '私密通话 • Discord 风格',
        ko: '개인 통화 • Discord 스타일',
      }),
      title: pickLang(language, {
        vi: 'Avatar tròn nháy theo nhạc, giữ phòng 60s & nhật ký cuộc gọi',
        en: 'Music-Reactive Call Avatars, 60s Hold & Call Logs',
        ja: '音楽連動アバター・60秒待機・通話履歴ログ',
        zh: '随音乐脉动的圆形头像、60秒保留与通话日志',
        ko: '음악 반응형 원형 아바타, 60초 유지 및 통화 로그',
      }),
      desc: pickLang(language, {
        vi: 'Giao diện gọi riêng avatar tròn nháy theo giọng nói và tiếng nhạc, giữ phòng 60 giây khi lỡ rời, popup cuộc gọi xếp chồng kiểu bìa album và ghi nhật ký cuộc gọi ngay trong DM.',
        en: 'Circular Discord-style avatars pulsing to voice and music, 60s grace hold with smooth exit animation on accidental drops, album-sleeve stacked invite deck, and inline DM call logs.',
        ja: '音声と音楽に合わせて光る円形アバター、誤退出時の60秒待機、アルバム風招待スタック、DM内の通話開始ログに対応。',
        zh: '圆形头像随语音和音乐节拍脉动，误退时静音保留房间 60 秒，支持专辑叠层来电弹窗与 DM 通话记录。',
        ko: '음성과 음악에 맞춰 반짝이는 원형 아바타, 이탈 시 60초 통화 유지, 앨범형 수신 덱 및 DM 통화 기록을 지원합니다.',
      }),
    },
    {
      icon: <Clock className="w-5 h-5 text-amber-400" />,
      tag: pickLang(language, {
        vi: 'Hẹn giờ thông minh • Recap',
        en: 'Sleep Timer & Recap',
        ja: 'タイマー & リキャップ',
        zh: '定时关闭 & 年度回顾',
        ko: '취침 타이머 & 요약',
      }),
      title: pickLang(language, {
        vi: 'Hẹn giờ tùy chỉnh giờ/phút, Hết album & Listening Recap',
        en: 'Custom Sleep Timer, End of Album & Listening Recap',
        ja: 'カスタムタイマー・アルバム終了停止 & リキャップ',
        zh: '自定义小时/分钟定时、专辑播完停止与听歌回顾',
        ko: '사용자 지정 취침 타이머, 앨범 종료 시 정지 및 리캡',
      }),
      desc: pickLang(language, {
        vi: 'Đặt hẹn giờ tắt nhạc tùy chọn đến 24 giờ, dừng ngay khi hết album, theo dõi thống kê nghe nhạc Listening Recap và hiển thị Discord Rich Presence.',
        en: 'Set any custom hours/minutes sleep timer up to 24h or stop automatically after the current album finishes, plus Listening Recap stats and Discord Rich Presence.',
        ja: '最大24時間の任意タイマーやアルバム終了時停止に加え、聴取レポートとDiscord Rich Presenceに対応。',
        zh: '支持长达 24 小时的自定义小时/分钟定时与专辑播完停止，并新增听歌回顾统计和 Discord 游玩状态同步。',
        ko: '최대 24시간 맞춤 타이머 및 앨범 종료 시 자동 정지 기능과 함께 청취 통계 리캡 및 Discord 활동을 표시합니다.',
      }),
    },
    {
      icon: <Radio className="w-5 h-5 text-sky-400" />,
      tag: pickLang(language, {
        vi: 'Tiết kiệm băng thông • P2P',
        en: 'Low Egress • P2P Direct',
        ja: 'P2Pダイレクト通信',
        zh: 'P2P 直连省流量',
        ko: 'P2P 직접 통화',
      }),
      title: pickLang(language, {
        vi: 'Gọi 1-1 ưu tiên P2P trực tiếp & chia sẻ tệp qua R2',
        en: 'Direct P2P 1-on-1 Voice & Fast Lazy Chunks',
        ja: '1対1 P2P直接通話 & R2高速メディア',
        zh: '1对1 P2P 直连语音与 R2 极速附件',
        ko: '1:1 P2P 직접 음성 통화 및 R2 빠른 첨부',
      }),
      desc: pickLang(language, {
        vi: 'Cuộc gọi thoại 1-1 ưu tiên WebRTC P2P trực tiếp (tự chuyển LiveKit khi cần), tối ưu gói tải lười và tải ảnh/tệp mượt qua Cloudflare R2.',
        en: 'Routes 1-on-1 DM voice over direct WebRTC P2P (0 GB relay bandwidth) with automatic LiveKit fallback, leaner chunks, and R2-backed media sharing.',
        ja: '1対1通話はWebRTC P2Pを優先（必要時は自動でLiveKitへ切替）し、R2経由の画像・ファイル共有を高速化。',
        zh: '私密通话优先走 WebRTC P2P 直连节省中转流量，必要时自动切换 LiveKit SFU，并通过 Cloudflare R2 加速图片附件加载。',
        ko: '1:1 통화는 WebRTC P2P를 우선 사용해 릴레이 대역폭을 아끼고 필요 시 LiveKit으로 자동 전환됩니다.',
      }),
    },
    {
      icon: <Globe className="w-5 h-5 text-rose-400" />,
      tag: pickLang(language, {
        vi: '5 ngôn ngữ • Giao diện co giãn',
        en: '5 Languages • Responsive UI',
        ja: '5言語対応 • レスポンシブ',
        zh: '5种语言 • 自适应布局',
        ko: '5개 언어 • 반응형 레이아웃',
      }),
      title: pickLang(language, {
        vi: 'Đồng bộ 5 ngôn ngữ & khung cửa sổ hẹp mượt mà',
        en: 'Complete 5-Language UI & Compact Narrow Layouts',
        ja: '5言語完全同期 & コンパクト表示改善',
        zh: '完整5语言同步与窄窗口自适应排版',
        ko: '5개 언어 완전 동기화 및 좁은 창 레이아웃 개선',
      }),
      desc: pickLang(language, {
        vi: 'Thống nhất 5 ngôn ngữ (Việt, Anh, Nhật, Trung, Hàn) ở Cài đặt, Equalizer, Cuộc gọi; nâng cấp bảng chọn giao diện Giáng sinh co giãn gọn đẹp.',
        en: 'Unifies Vietnamese, English, Japanese, Chinese, and Korean across Settings, Equalizer, and Calls with container-query responsive layouts.',
        ja: '設定・イコライザー・通話画面の5言語を統一し、狭いウィンドウでも崩れないレスポンシブUIに刷新。',
        zh: '在设置、均衡器与通话流程中全面统一 5 种语言，并利用容器查询优化窄窗口主题面板排版。',
        ko: '설정, 이퀄라이저, 통화 화면의 5개 언어를 하나로 통일하고 좁은 창에서도 깔끔한 반응형 패널을 제공합니다.',
      }),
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
