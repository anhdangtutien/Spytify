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
        vi: 'Bảo mật Toàn diện • v1.3.10',
        en: 'End-to-End Hardening • v1.3.10',
        ja: '全面セキュリティ強化 • v1.3.10',
        zh: '全面安全加固 • v1.3.10',
        ko: '전면 보안 강화 • v1.3.10',
      }),
      title: pickLang(language, {
        vi: 'Chữ ký Client chính thức, SHA-256 OTA, Khóa Realtime Chat & Đổi mật khẩu Email OTP',
        en: 'Official Client Attestation, SHA-256 OTA, Realtime Chat Verification & Email OTP',
        ja: '公式クライアント署名・SHA-256 OTA・リアルタイム検証・メールOTP対応',
        zh: '官方客户端签名、SHA-256 更新校验、实时消息核验与邮箱验证码改密',
        ko: '공식 클라이언트 서명·SHA-256 OTA·실시간 채팅 검증·이메일 OTP 비밀번호 변경',
      }),
      desc: pickLang(language, {
        vi: 'Xác thực chữ ký bản phát hành chính thức từ Rust, kiểm tra SHA-256 file cài đặt khi cập nhật OTA, đối chiếu tin nhắn Realtime trực tiếp từ máy chủ để chặn giả mạo sửa/xóa DM, và bổ sung xác minh Email OTP thật khi đổi mật khẩu.',
        en: 'Signs official desktop API calls from native Rust, verifies OTA installer SHA-256 checksums before execution, reconciles DM/server chat edits against server records to block broadcast spoofing, and adds real Email OTP verification to password changes.',
        ja: 'Rust 側での公式クライアント署名、OTA インストーラーの SHA-256 検証、サーバー記録との照合による DM/サーバー編集偽装の遮断、パスワード変更時のメール OTP 認証を実装しました。',
        zh: '从原生 Rust 端签名官方 API 请求，在执行 OTA 更新前校验安装包 SHA-256，结合服务端记录核验实时聊天编辑以防伪造，并在修改密码流程中加入真实邮箱 OTP 验证。',
        ko: '네이티브 Rust에서 공식 API 호출에 서명하고 OTA 설치 파일 SHA-256을 검증하며, 실시간 DM/서버 메시지 편집을 서버 기록과 대조하고 비밀번호 변경에 실제 이메일 OTP 인증을 추가했습니다.',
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
