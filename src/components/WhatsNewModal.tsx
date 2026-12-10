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
        vi: 'Bảo mật Phase 6 • v1.4.2',
        en: 'Phase 6 Security • v1.4.2',
        ja: 'セキュリティ強化 Phase 6 • v1.4.2',
        zh: '第 6 阶段安全加固 • v1.4.2',
        ko: '보안 강화 Phase 6 • v1.4.2',
      }),
      title: pickLang(language, {
        vi: 'Khóa CSP Tauri, SHA-256 bắt buộc cho OTA/ffmpeg/yt-dlp & Upstash Rate-Limit toàn hệ thống',
        en: 'Strict Tauri CSP, Mandatory SHA-256 for OTA/ffmpeg/yt-dlp & Full Upstash Rate Limiting',
        ja: 'Tauri CSP 有効化・OTA/ffmpeg/yt-dlp の SHA-256 必須検証・全面分散レート制限',
        zh: '启用严格 Tauri CSP、OTA/ffmpeg/yt-dlp 强制 SHA-256 校验与全接口分布式限流',
        ko: '엄격한 Tauri CSP 적용, OTA/ffmpeg/yt-dlp 필수 SHA-256 검증 및 전체 분산 속도 제한',
      }),
      desc: pickLang(language, {
        vi: 'Bật Content Security Policy, thu hẹp assetProtocol đúng định dạng nhạc/video, ép fail-closed SHA-256 cho updater & trình tải, chuyển 100% API sang Upstash Redis và khóa ghi trực tiếp ngoài luồng.',
        en: 'Enables Content Security Policy, scopes assetProtocol strictly to media extensions, enforces fail-closed SHA-256 checks across OTA & download tools, and moves all endpoints onto Upstash Redis rate limiting.',
        ja: 'CSPとメディア拡張子限定スコープを有効化し、OTAやダウンロードツールのSHA-256検証を必須化、全APIにUpstash分散レート制限を適用しました。',
        zh: '启用内容安全策略并将本地资源协议限定为音视频格式，更新器与下载工具强制 fail-closed SHA-256 校验，并将全部 API 接入 Upstash 分布式限流。',
        ko: 'CSP 활성화 및 미디어 확장자 범위 제한, OTA/다운로더 필수 SHA-256 검증, 전 API의 Upstash 분산 속도 제한을 적용했습니다.',
      }),
    },
    {
      icon: <Sparkles className="w-5 h-5 text-rose-400" />,
      tag: pickLang(language, {
        vi: 'Trang chủ mới • Big Update',
        en: 'Home Redesign • Big Update',
        ja: 'ホーム刷新 • Big Update',
        zh: '主页焕新 • Big Update',
        ko: '홈 개편 • Big Update',
      }),
      title: pickLang(language, {
        vi: 'Thiết kế lại Trang chủ Obsidian, Smart DJ, Daily/Weekly Mix & Top 10',
        en: 'Redesigned Obsidian Home, Smart DJ, Daily/Weekly Mix & Top 10 Cards',
        ja: 'Obsidian ホーム刷新・Daily/Weekly Mix・Top 10 バナーデザイン',
        zh: '全新黑曜石主页、Daily/Weekly Mix 与 Top 10 封面标题横幅',
        ko: '옵시디언 홈 개편, Daily/Weekly Mix 및 Top 10 배너 카드',
      }),
      desc: pickLang(language, {
        vi: 'Làm mới toàn bộ Trang chủ với Daily Mix theo ngày, Weekly Mix từ Tuần 1, Nghệ sĩ hay nghe nổi bật, Top 10 gọn gàng hơn và kệ Browse thể loại trong Tìm kiếm.',
        en: 'Brings a cleaner Obsidian & Christmas showcase with Daily Mix, Week-1-based Weekly Mix, Artist Mix shelves, streamlined Top 10 cards, and Search Browse Categories across 5 languages.',
        ja: 'Daily Mix・Weekly Mix・おすすめアーティスト・洗練された Top 10 カード・ジャンルブラウズを5言語で統一刷新しました。',
        zh: '带来每日更新的 Daily Mix、从第 1 周起算的 Weekly Mix、常听艺人专区、精简版 Top 10 卡片及搜索分类浏览。',
        ko: '일간 Daily Mix, 1주차부터 시작하는 Weekly Mix, 아티스트 믹스, 간결한 Top 10 카드 및 장르 탐색을 새롭게 디자인했습니다.',
      }),
    },
    {
      icon: <Radio className="w-5 h-5 text-sky-400" />,
      tag: pickLang(language, {
        vi: 'Video MP4 • Checklist Album',
        en: 'Local MP4 • Album Checklist',
        ja: 'ローカルMP4・ダウンロード選択',
        zh: '本地 MP4 视频・下载清单',
        ko: '로컬 MP4・다운로드 체크리스트',
      }),
      title: pickLang(language, {
        vi: 'Phát Video MP4 cục bộ nhãn LOSSLESS, Popup tải Video/Nhạc & sửa Repeat 1',
        en: 'Local MP4 Floating Video (LOSSLESS), Audio/Video Download Popup & Repeat-One Fix',
        ja: 'LOSSLESS フローティング MP4 再生・形式選択ポップアップ・1曲リピート修正',
        zh: '本地 MP4 悬浮视频 (LOSSLESS 标识)、音视频下载弹窗与单曲循环修复',
        ko: 'LOSSLESS 플로팅 MP4 재생, 오디오/비디오 다운로드 팝업 및 한 곡 반복 수정',
      }),
      desc: pickLang(language, {
        vi: 'Quét và phát video .mp4 trên máy ở khung nổi với mác LOSSLESS không trùng tiếng; chọn tải Audio Only hay Video MP4 kèm checklist từng bài khi tải Album, và sửa lỗi dừng bài khi bật lặp 1.',
        en: 'Scans local .mp4 files and plays embedded video inside the floating player with a LOSSLESS badge without double audio; lets you choose Audio vs MP4 Video + per-track Album checklist when downloading, and fixes Repeat-One stalls.',
        ja: 'ローカル .mp4 の映像を音ズレ・二重再生なしでフローティング再生し、曲/アルバムダウンロード時の形式選択とチェックリスト、1曲リピートの停止不具合を修正しました。',
        zh: '支持扫描并在悬浮窗无重音同步播放本地 .mp4 视频（带 LOSSLESS 标识），下载歌曲或专辑时可选音频/MP4视频与勾选清单，并修复单曲循环及进度条闪烁。',
        ko: '로컬 .mp4 영상을 오디오 중복 없이 플로팅 창에서 재생하고, 다운로드 시 오디오/MP4 선택 및 앨범 체크리스트를 제공하며 1곡 반복 멈춤을 수정했습니다.',
      }),
    },
    {
      icon: <PhoneCall className="w-5 h-5 text-violet-400" />,
      tag: pickLang(language, {
        vi: 'Spy Jam • Hỗ trợ & Hàng đợi',
        en: 'Spy Jam • Support & Queue',
        ja: 'Spy Jam・サポート・キュー',
        zh: 'Spy Jam・支持工单・队列',
        ko: 'Spy Jam・지원・대기열',
      }),
      title: pickLang(language, {
        vi: 'Ghim & Lịch sử tin nhắn, Dán ảnh báo lỗi Ctrl+V & Tạo Album từ Hàng đợi',
        en: 'Pinned Chat & Edit History, Ctrl+V Support Screenshots & Queue Album Actions',
        ja: 'ピン留め・編集履歴・サポート画像貼付・キューからアルバム作成',
        zh: '消息置顶与编辑历史、工单截图粘贴及队列直接创建专辑',
        ko: '메시지 고정/기록, 지원 티켓 스크린샷 붙여넣기 및 대기열 앨범 추가',
      }),
      desc: pickLang(language, {
        vi: 'Ghim tin nhắn & xem lịch sử chỉnh sửa trong Server/DM, dán tối đa 3 ảnh lỗi trực tiếp vào Trung tâm Hỗ trợ (giữ bản nháp), và thêm nút Tạo album / Thêm vào album ngay trong Hàng đợi.',
        en: 'Pin messages and inspect edit history in server & DM chats, paste/upload up to 3 screenshots in the Support Desk with draft persistence, and create or add to albums straight from the Queue modal.',
        ja: 'サーバー/DMでのピン留め・編集履歴表示、サポート窓口への画像3枚貼付・下書き保持、キュー画面からのアルバム作成/追加を追加しました。',
        zh: '支持频道与私信置顶及查看历史记录、反馈工单 Ctrl+V 粘贴最多 3 张截图且保留草稿，并在播放队列新增创建与加入专辑按钮。',
        ko: '서버/DM 메시지 고정 및 수정 기록, 지원 티켓 이미지 최대 3장 붙여넣기(임시저장 유지), 대기열 내 앨범 생성/추가 버튼을 추가했습니다.',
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
