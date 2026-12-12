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
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: pickLang(language, {
        vi: 'Kho nhạc & Video • v1.4.7',
        en: 'Catalog & Video • v1.4.7',
        ja: 'カタログ & 動画 • v1.4.7',
        zh: '曲库与视频 • v1.4.7',
        ko: '카탈로그 및 비디오 • v1.4.7',
      }),
      title: pickLang(language, {
        vi: 'Spytify Catalog (Kho nhạc & MV), Hồ sơ nghệ sĩ & Trình phát toàn màn hình Ambient',
        en: 'Spytify Catalog (Tracks & MV), Artist Profiles & Ambient Full-Layout Video',
        ja: 'Spytify カタログ（楽曲＆MV）・アーティスト詳細・アンビエント全画面再生',
        zh: 'Spytify 曲库（音频与 MV）、歌手主页与全屏氛围感视频播放',
        ko: 'Spytify 카탈로그(음원 & MV), 아티스트 프로필 및 앰비언트 전체 화면 재생',
      }),
      desc: pickLang(language, {
        vi: 'Bổ sung kho nhạc Spytify Catalog kèm tải & phát Video MV, trang nghệ sĩ riêng, bộ lọc kiểm duyệt và chế độ phóng to video toàn khung có dải viền màu bìa album dịu mắt.',
        en: 'Adds the curated Spytify Catalog with audio & MV video streaming, artist profile views, moderation filters, and full-layout / enlarged video playback with ambient cover-glow letterbox bars.',
        ja: 'オーディオとMV動画の配信・再生に対応したSpytifyカタログ、アーティストプロフィール、モデレーション機能、ジャケット色連動の拡大・全画面再生を追加しました。',
        zh: '新增支持音频与 MV 视频播放的 Spytify 曲库、歌手个人主页、内容审核管理以及带专辑封面氛围光边的全屏/放大视频模式。',
        ko: '오디오 및 MV 영상 스트리밍을 지원하는 Spytify 카탈로그, 아티스트 프로필, 관리 필터와 앨범 커버 색상의 앰비언트 확대/전체 화면 모드를 추가했습니다.',
      }),
    },
    {
      icon: <Sparkles className="w-5 h-5 text-emerald-400" />,
      tag: pickLang(language, {
        vi: 'Trải nghiệm • v1.4.6',
        en: 'Playback • v1.4.6',
        ja: '再生体験 • v1.4.6',
        zh: '播放体验 • v1.4.6',
        ko: '재생 경험 • v1.4.6',
      }),
      title: pickLang(language, {
        vi: 'Cân bằng âm lượng luôn bật, timeline 12/18/24 FPS & Nightcore xuyên suốt',
        en: 'Always-On Loudness, 12/18/24 FPS Timeline & Consistent Nightcore',
        ja: '音量平準化を常時有効化・12/18/24 FPSタイムライン・Nightcoreを常時適用',
        zh: '响度均衡常开、12/18/24 FPS 进度条与 Nightcore 全程生效',
        ko: '음량 평준화 상시 활성화, 12/18/24 FPS 타임라인 및 Nightcore 일관 적용',
      }),
      desc: pickLang(language, {
        vi: 'Cân bằng âm lượng giữa YouTube, Audius và nhạc máy được bật mặc định bằng compressor native nên gần như không tốn thêm CPU/RAM. Thanh timeline chạy 12/18/24 FPS theo chế độ hiệu năng thấp/trung bình/cao, và Nightcore/Slowed giữ đúng tốc độ cho cả bài đã tải lẫn nguồn online.',
        en: 'Loudness normalization is now always on via a native compressor with negligible CPU/RAM cost. The timeline runs at 12/18/24 FPS for low/medium/high performance modes, and Nightcore/Slowed keeps its speed across downloaded and online sources.',
        ja: '音量平準化はネイティブコンプレッサーにより常時有効（CPU/RAM負荷はほぼ無し）。タイムラインは低/中/高パフォーマンスで12/18/24 FPS、Nightcore/Slowedはダウンロード済み・オンライン双方で速度を維持します。',
        zh: '响度均衡现在默认常开，使用原生压缩器，几乎不增加 CPU/RAM 占用。进度条按低/中/高性能模式以 12/18/24 FPS 运行，Nightcore/Slowed 在已下载与在线音源上均保持速度。',
        ko: '음량 평준화가 네이티브 컴프레서로 항상 켜져 있으며 CPU/RAM 부담이 거의 없습니다. 타임라인은 저/중/고 성능 모드에서 12/18/24 FPS로 동작하고, Nightcore/Slowed는 다운로드 및 온라인 음원 모두에서 속도를 유지합니다.',
      }),
    },
    {
      icon: <Sparkles className="w-5 h-5 text-emerald-400" />,
      tag: pickLang(language, {
        vi: 'Hiệu năng tối ưu • v1.4.5',
        en: 'Performance Engine • v1.4.5',
        ja: 'パフォーマンス強化 • v1.4.5',
        zh: '性能优化 • v1.4.5',
        ko: '성능 최적화 • v1.4.5',
      }),
      title: pickLang(language, {
        vi: 'YouTube Audio-Only mặc định, Windows EcoQoS, Cache bìa đĩa & Chế độ nhẹ',
        en: 'Audio-Only YouTube Default, Windows EcoQoS, Disk Cover Cache & Low-Power Mode',
        ja: 'YouTube音声優先・Windows EcoQoS・カバーディスクキャッシュ・省電力モード',
        zh: '默认纯音频 YouTube、Windows 节能模式、封面磁盘缓存与轻量模式',
        ko: 'YouTube 오디오 우선, Windows 절전 모드, 커버 디스크 캐시 및 저전력 모드',
      }),
      desc: pickLang(language, {
        vi: 'Nghe YouTube Desktop không dựng iframe ngầm khi đóng MV, tự chuyển Efficiency Mode 🍃 lúc thu nhỏ, lưu cache ảnh bìa ra ổ đĩa có tự dọn, và thêm công tắc Cân bằng âm lượng (Loudness Normalization) + Chế độ nhẹ.',
        en: 'Streams YouTube Desktop audio-only without background iframes while MV is closed, engages Windows EcoQoS 🍃 when minimized, auto-prunes disk-cached album art, and adds Loudness Normalization + Low-Power Mode.',
        ja: 'MVを閉じている間はiframeを生成せず音声のみで再生し、最小化時のEcoQoS有効化・カバーキャッシュ自動整理・音量平準化・省電力モードを追加しました。',
        zh: '桌面端关闭 MV 时默认纯音频播放不挂载 iframe，最小化自动启用 EcoQoS 节能，封面自动清理磁盘缓存，并新增响度均衡与轻量模式开关。',
        ko: 'MV가 닫혀 있을 때 iframe 없이 오디오만으로 재생하며, 최소화 시 Windows EcoQoS 적용, 커버 캐시 자동 정리, 음량 평준화 및 저전력 모드를 제공합니다.',
      }),
    },
    {
      icon: <Radio className="w-5 h-5 text-sky-400" />,
      tag: pickLang(language, {
        vi: 'Discord Listen Together',
        en: 'Discord Listen Together',
        ja: 'Discord 一緒に聴く',
        zh: 'Discord 一起听',
        ko: 'Discord 함께 듣기',
      }),
      title: pickLang(language, {
        vi: 'Nút "Cùng nghe trên Spytify" trên Discord RPC & đồng bộ thời gian thực',
        en: '"Listen Along on Spytify" Discord RPC Buttons & Realtime Host Badge',
        ja: 'Discord「Spytifyで一緒に聴く」ボタン・リアルタイム同期',
        zh: 'Discord「在 Spytify 一起听」按钮与实时同步人数提醒',
        ko: 'Discord "Spytify에서 함께 듣기" 버튼 및 실시간 호스트 배지',
      }),
      desc: pickLang(language, {
        vi: 'Bạn bè bấm "Cùng nghe trên Spytify" sẽ mở thẳng app qua spytify:// đồng bộ bài/giây theo thời gian thực (hiển thị số người đang cùng nghe với Host) hoặc dẫn tới trang tải nếu chưa cài.',
        en: 'Friends clicking "Listen Along on Spytify" launch your session directly via spytify:// with realtime sync (and a live listener badge for hosts) or land on the download page.',
        ja: 'Discordのボタンから spytify:// で直接同期再生に参加でき、ホスト側には同時視聴人数バッジを表示します（未導入時はダウンロード案内へ移動）。',
        zh: '好友点击 Discord 按钮即可通过 spytify:// 直接进入实时同步播放，房主可看到实时同听人数，未安装时自动跳转下载引导页。',
        ko: '친구가 버튼을 누르면 spytify://로 앱이 실행되어 실시간으로 함께 듣기에 참여하며, 호스트 화면에 동시 청취자 배지가 표시됩니다.',
      }),
    },
    {
      icon: <ShieldCheck className="w-5 h-5 text-violet-400" />,
      tag: pickLang(language, {
        vi: 'Bảo mật & Chất lượng âm thanh',
        en: 'Defense-in-Depth Security',
        ja: '多層防御セキュリティ',
        zh: '纵深安全加固',
        ko: '심층 보안 강화',
      }),
      title: pickLang(language, {
        vi: 'Siết SSRF Audius/Loopback, Allowlist Deep Link, khóa DevTools Release & JSON Guard',
        en: 'Hardened Audius SSRF, Deep-Link Allowlists, Release DevTools Lock & JSON Guard',
        ja: 'Audius SSRF防御・Deep Link検証・DevTools無効化・JSONファイル制限',
        zh: '加固 Audius SSRF、Deep Link 白名单校验、关闭正式版 DevTools 与 JSON 校验',
        ko: 'Audius SSRF 방어, 딥링크 허용 목록 검증, 릴리스 DevTools 비활성화 및 JSON 보호',
      }),
      desc: pickLang(language, {
        vi: 'Bổ sung kiểm tra redirect SSRF, lọc allowlist nguồn spytify:// & host_sync, khóa save/read text file chỉ đọc ghi tệp .json và gỡ shell cmd khỏi luồng OAuth.',
        en: 'Enforces upstream redirect SSRF checks, strict spytify:// & host_sync track allowlists, restricts backup commands strictly to .json files, removes cmd.exe from OAuth, and strips DevTools from releases.',
        ja: 'リダイレクトSSRF検証・spytify://ホワイトリスト・バックアップコマンドの.json限定・OAuthからのcmd.exe排除・リリース版DevTools無効化を実装しました。',
        zh: '强制校验上游重定向 SSRF、spytify:// 白名单与 64-bit 随机房间号、限制备份读写仅限 .json 文件并移除 Release DevTools。',
        ko: '리다이렉트 SSRF 차단, spytify:// 허용 목록 및 64비트 방 ID 적용, 백업 파일 .json 제한 및 릴리스 DevTools 제거를 완료했습니다.',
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
