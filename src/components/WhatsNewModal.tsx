import React from 'react';
import { ShieldCheck, PhoneCall, Radio, Wrench, X, CheckCircle2, Sparkles } from 'lucide-react';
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
      icon: <ShieldCheck className="w-5 h-5 text-emerald-400" />,
      tag: pickLang(language, {
        vi: 'Bảo mật & Đồng bộ • v1.3.8',
        en: 'Full Security Hardening',
        ja: '全面セキュリティ強化',
        zh: '全面安全加固',
        ko: '전면 보안 강화',
      }),
      title: pickLang(language, {
        vi: 'Khoá OTA, Proxy LAN, LiveKit, Community API & chống poison-pill',
        en: 'Trusted OTA, LAN Proxy Auth, Community API & Sanitizer Guards',
        ja: 'OTA・LAN Proxy・LiveKit・コミュニティAPI・サニタイズ保護',
        zh: '可信更新、局域网代理鉴权、社区接口与防崩溃过滤',
        ko: '신뢰 OTA·LAN 프록시 인증·커뮤니티 API 및 입력 필터 강화',
      }),
      desc: pickLang(language, {
        vi: 'Ghìm tải cập nhật từ GitHub Releases chính thức, xác thực token proxy LAN + chặn SSRF, siết quyền LiveKit & /api/community chống leo thang admin/giả danh, chặn argument injection yt-dlp, lọc payload crash UI, đồng bộ khôi phục danh sách server tự động, API theo dõi mới và sửa lỗi 502 khi gửi ảnh/tin nhắn.',
        en: 'Pins OTA updates to official GitHub Releases, secures LAN proxy routes with session tokens & SSRF filtering, enforces membership & role checks on /api/livekit-token and /api/community, hardens yt-dlp arguments, sanitizes Realtime chat payloads, and fixes self-healing server sync, follow-graph APIs, and 502 message/image send errors.',
        ja: '公式 GitHub Releases への更新固定、LAN プロキシ認証と SSRF 防止、/api/livekit-token・/api/community の権限検証、yt-dlp 引数保護、チャットペイロードのサニタイズを一括実装。',
        zh: '锁定官方 GitHub Releases 更新源，为局域网代理启用令牌鉴权与 SSRF 拦截，在 /api/livekit-token 与 /api/community 校验身份与权限，加固 yt-dlp 参数并过滤异常消息载荷。',
        ko: '공식 GitHub Releases 업데이트 검증, LAN 프록시 토큰 및 SSRF 차단, /api/livekit-token·/api/community 권한 검증, yt-dlp 인자 보호 및 채팅 페이로드 필터링을 적용했습니다.',
      }),
    },
    {
      icon: <Radio className="w-5 h-5 text-sky-400" />,
      tag: pickLang(language, {
        vi: 'Chuyển bài mượt • Thư viện',
        en: 'Flicker-Free • Library',
        ja: 'シームレス再生',
        zh: '丝滑切歌',
        ko: '매끄러운 전환',
      }),
      title: pickLang(language, {
        vi: 'Chuyển nhạc hết nháy, quét thư mục tự động & lọc lịch sử phát',
        en: 'Flicker-Free Track Switching, Auto Local Load & Played Tabs',
        ja: '曲切り替えのチラつき解消 & 自動ローカル読込',
        zh: '切歌零闪烁、自动加载本地库与已播来源筛选',
        ko: '곡 전환 깜빡임 제거 및 로컬 폴더 자동 스캔',
      }),
      desc: pickLang(language, {
        vi: 'Tái sử dụng trình phát mượt khi chuyển bài (hết nháy nút Play/thanh tiến trình), tự động nạp đủ bài trong thư mục cục bộ và chỉ hiện các bài đã nghe ở tab YouTube/SoundCloud/Audius.',
        en: 'Eliminates UI/iframe flicker during track switches and crossfade, automatically loads full local folders on startup, and keeps YouTube/SoundCloud/Audius tabs strictly focused on tracks you actually played.',
        ja: '曲切り替え時の再生ボタン・シークバーの点滅を解消し、起動時のローカルフォルダ自動読込や再生済み履歴フィルタを改善。',
        zh: '优化切歌与淡入淡出时的播放器及频谱渲染消除闪烁，启动自动完整加载本地目录，并在各平台标签页仅展示真实听过的曲目。',
        ko: '트랙 전환 시 깜빡임을 없애고, 시작 시 로컬 폴더를 자동 로드하며 YouTube/SoundCloud/Audius 탭에 실제 재생한 곡만 표시합니다.',
      }),
    },
    {
      icon: <PhoneCall className="w-5 h-5 text-violet-400" />,
      tag: pickLang(language, {
        vi: 'Spy Jam • Thoại & Share',
        en: 'Spy Jam • Voice & Share',
        ja: '通話 & 画面共有',
        zh: '语音 & 屏幕共享',
        ko: '음성 & 화면 공유',
      }),
      title: pickLang(language, {
        vi: 'Cài đặt Mic/Loa/FPS thật, sửa share màn hình & chống gửi trùng ảnh',
        en: 'Live Mic/Noise Gate Controls, Fullscreen Share Fix & Chat Polish',
        ja: '音声設定のリアルタイム反映・画面共有 & 画像重複防止',
        zh: '实时麦克风/降噪控制、全屏共享修复与防重复发图',
        ko: '실시간 마이크/노이즈 게이트 적용 및 화면 공유 개선',
      }),
      desc: pickLang(language, {
        vi: 'Áp dụng trực tiếp ngưỡng lọc tạp âm (Noise Gate), đổi Mic/Loa và FPS chia sẻ màn hình ngay trong cuộc gọi; sửa lỗi phóng to/đè khung khi share màn hình và ngăn double-click dán gửi 2 ảnh.',
        en: 'Applies live Web Audio noise gate, mic/speaker routing, and 720p/1080p 30/60fps changes mid-call; fixes screen-share fullscreen overlap & remote viewing, and prevents duplicate clipboard image sends.',
        ja: '通話中のノイズゲート・入出力デバイス・FPS変更を即時反映し、全画面共有の重なり不具合や画像二重送信を修正。',
        zh: '支持通话中实时生效的降噪门限、麦/扬声器切换与画质帧率调节，修复全屏共享遮挡与对端观看问题，并阻止双击连发重复截图。',
        ko: '통화 중 실시간 노이즈 게이트와 입출력/해상도/FPS 변경을 반영하고 화면 공유 전체화면 겹침 및 이미지 중복 전송을 수정했습니다.',
      }),
    },
    {
      icon: <Wrench className="w-5 h-5 text-amber-400" />,
      tag: pickLang(language, {
        vi: 'Sửa ứng dụng • Hỗ trợ',
        en: 'App Repair • Support',
        ja: 'アプリ修復・サポート',
        zh: '应用修复・联系支持',
        ko: '앱 복구・지원',
      }),
      title: pickLang(language, {
        vi: 'Sửa ứng dụng 1 chạm, đồng bộ Light/Giáng sinh & thông tin liên hệ',
        en: 'One-Click Repair App, Album Theme Harmony & Contact Info',
        ja: 'ワンクリック修復・テーマ統一・お問い合わせ情報',
        zh: '一键修复重装、浅色/圣诞专辑配色统一与联系支持',
        ko: '원클릭 앱 복구, 앨범 테마 통일 및 연락처 안내',
      }),
      desc: pickLang(language, {
        vi: 'Thêm nút Sửa ứng dụng cạnh Kiểm tra cập nhật để tải vá cài đè tức thì, đồng bộ giao diện Album ở chế độ Sáng/Giáng sinh, nhớ trạng thái thu thanh Spy Jam và thêm mục Giới thiệu & Liên hệ (0817 238 929).',
        en: 'Adds a one-click Repair App reinstall trigger beside Check for Updates, harmonizes Album View across Light & Christmas themes, remembers manual Spy Jam bar states, and adds About & Contact details.',
        ja: '更新確認の横に「アプリ修復」ボタンを追加し、Light/Christmas モードのアルバム配色を統一、Spy Jam バー状態の記憶に対応。',
        zh: '在检查更新旁新增一键「修复应用」强制重装功能，统一浅色与圣诞专辑配色并新增关于与联系方式。',
        ko: '업데이트 확인 옆에 원클릭 앱 복구 재설치 버튼을 추가하고 라이트/크리스마스 앨범 테마와 연락처 정보를 반영했습니다.',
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
