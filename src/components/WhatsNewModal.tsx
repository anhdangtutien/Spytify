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
        vi: 'Obsidian Redesign & Spy Jam • v1.5.0',
        en: 'Obsidian Redesign & Spy Jam • v1.5.0',
        ja: 'Obsidian刷新 & Spy Jam • v1.5.0',
        zh: 'Obsidian 焕新与 Spy Jam • v1.5.0',
        ko: 'Obsidian 개편 & Spy Jam • v1.5.0',
      }),
      title: pickLang(language, {
        vi: 'Obsidian thuần cho Spy Jam & Popup, Dock hồ sơ nổi kiểu Discord, Tua timeline mượt & Tìm kiếm nâng cấp',
        en: 'Pure Obsidian Spy Jam & Popups, Discord-style Floating Profile Dock, Silky Scrubbing & Search Upgrades',
        ja: 'Spy Jam・ポップアップの純Obsidian化、Discord風フローティングドック、滑らかなシーク＆検索強化',
        zh: 'Spy Jam 与弹窗纯黑 Obsidian 统一、Discord 风格悬浮资料栏、顺滑进度条与搜索增强',
        ko: 'Spy Jam·팝업 순수 Obsidian 통일, Discord 스타일 플로팅 프로필 독, 부드러운 탐색 및 검색 개선',
      }),
      desc: pickLang(language, {
        vi: 'Thiết kế lại Spy Jam với tông Obsidian thuần, thanh vị trí trên cùng, dock profile nổi trải 2 cột, lưu vị trí cuộn từng kênh/DM; bỏ khung viền dư ở Trang chủ, Tìm kiếm và Hàng đợi; đưa lịch sử tìm kiếm lên searchbar và thêm bộ lọc Spytify; kéo tua timeline trực tiếp bằng Pointer Capture không nháy vị trí; giữ phiên API Spytify Artist lâu hơn cùng Daily/Weekly Mix 06–07 và thêm kênh YouTuber/Streamer tùy chỉnh.',
        en: 'Redesigned Spy Jam in pure neutral Obsidian with a top location bar, 2-column floating profile dock, and per-channel/DM scroll memory; borderless Home, Search, and Queue lists; top searchbar history dropdown with a Spytify filter; pointer-captured timeline scrubbing without position jumps; persistent Spytify Artist API sessions, Daily/Weekly Mix 06–07, and custom YouTube creator discovery.',
        ja: 'Spy Jamを純Obsidianトーンで刷新し、上部ロケーションバー、2列またぎのフローティングプロフィール、チャンネル/DM別のスクロール位置記憶を追加。検索バー履歴ドロップダウンやSpytifyフィルター、ポインターキャプチャによる滑らかなシーク、Daily/Weekly Mix 06–07にも対応しました。',
        zh: '采用纯黑 Obsidian 重绘 Spy Jam，新增顶部位置栏、跨双列悬浮资料栏与频道/私信滚动记忆；搜索栏下拉历史与 Spytify 筛选；Pointer Capture 无跳动拖动进度条；支持 Daily/Weekly Mix 06–07 与自定义创作者频道。',
        ko: 'Spy Jam을 순수 Obsidian 톤으로 개편하고 상단 위치 바, 2열 플로팅 프로필 독, 채널/DM별 스크롤 위치 기억을 추가했습니다. 상단 검색바 기록 드롭다운과 Spytify 필터, Pointer Capture 기반 부드러운 타임라인 탐색, Daily/Weekly Mix 06–07을 지원합니다.',
      }),
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: pickLang(language, {
        vi: 'Video toàn layout & Tải MP4 • v1.4.8',
        en: 'Theater Video & MP4 Quality • v1.4.8',
        ja: '全画面ビデオ & MP4画質 • v1.4.8',
        zh: '全屏视频与 MP4 画质 • v1.4.8',
        ko: '전체 화면 비디오 & MP4 화질 • v1.4.8',
      }),
      title: pickLang(language, {
        vi: 'Thanh tiêu đề & mini player bar luôn hiện, chọn độ phân giải MP4, thẻ LIVE cho kênh YouTube',
        en: 'Always-visible video chrome, pickable MP4 resolution and LIVE cards for YouTube channels',
        ja: 'ビデオヘッダーとミニバーを常時表示、MP4解像度の選択、YouTubeチャンネルのLIVEカード',
        zh: '视频标题栏与迷你播放条常驻、可选 MP4 分辨率、YouTube 频道 LIVE 卡片',
        ko: '비디오 헤더·미니 플레이어바 상시 표시, MP4 해상도 선택, YouTube 채널 LIVE 카드',
      }),
      desc: pickLang(language, {
        vi: 'Chế độ toàn layout giữ cố định thanh tiêu đề video và mini player bar (không tự ẩn), bổ sung ambient cho phần letterbox; tải MP4 chọn 2160p/1440p/1080p/720p/480p/360p và tải lại cùng URL khi muốn đổi độ phân giải; modal kênh YouTube hiện thẻ LIVE khi kênh đang phát trực tuyến, ưu tiên live trước; ô card Trang chủ đồng kích thước và nhiều tối ưu hiệu năng phát nhạc.',
        en: 'Theater mode now keeps the video header and mini player bar permanently visible (no auto-hide) with ambient letterbox glow; MP4 downloads let you pick 2160p/1440p/1080p/720p/480p/360p and re-download the same URL to change resolution; YouTube channel modals surface a LIVE card first when the channel is streaming; Home cards are size-aligned and playback got several performance fixes.',
        ja: 'シアターモードではビデオヘッダーとミニバーを常時表示（自動非表示なし）、レターボックスのアンビエント表示を追加。MP4は2160p/1440p/1080p/720p/480p/360pから選択可能で、同じURLを再ダウンロードして解像度を変更できます。YouTubeチャンネルのモーダルは配信中にLIVEカードを先頭表示し、ホームのカードはサイズを統一、再生パフォーマンスも改善しました。',
        zh: '影院模式固定显示视频标题栏与迷你播放条（不再自动隐藏），并为黑边加入环境光；MP4 下载可选 2160p/1440p/1080p/720p/480p/360p，并可重新下载同一 URL 更换分辨率；YouTube 频道弹窗在直播时优先显示 LIVE 卡片；首页卡片尺寸统一并带来多项播放性能优化。',
        ko: '시어터 모드에서 비디오 헤더와 미니 플레이어바를 항상 표시(자동 숨김 없음)하고 레터박스에 앰비언트를 추가했습니다. MP4 다운로드는 2160p/1440p/1080p/720p/480p/360p 선택과 동일 URL 재다운로드로 해상도 변경이 가능합니다. YouTube 채널 모달은 방송 중일 때 LIVE 카드를 먼저 보여주며, 홈 카드 크기를 통일하고 재생 성능도 개선했습니다.',
      }),
    },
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
        className="w-full max-w-lg rounded-2xl bg-[#0a0a0a] border border-white/15 shadow-[0_25px_70px_rgba(0,0,0,0.95)] overflow-hidden flex flex-col max-h-[85vh] animate-scaleUp text-white"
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
