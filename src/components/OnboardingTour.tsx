import React, { useEffect, useMemo, useState, useCallback } from 'react';
import {
  Sparkles,
  Search,
  Compass,
  FolderPlus,
  Heart,
  Download,
  GripVertical,
  Play,
  ArrowRight,
  ArrowLeft,
  X,
  Check,
  Disc,
  ListMusic,
  CheckCircle2,
  MousePointerClick,
  Headphones,
  MessageSquare,
  Users,
  Radio,
} from 'lucide-react';
import { SpyJamIcon } from './Icons';
import { ViewType } from '../types';
import { LanguageCode } from '../locales/i18n';
import { getContrastTextColor } from '../utils/trackUtils';

export const ONBOARDING_COMPLETED_KEY = 'spytify_onboarding_completed';
export const ONBOARDING_AUTO_SHOW_KEY = 'spytify_onboarding_auto_show';

interface OnboardingTourProps {
  isOpen: boolean;
  onClose: (completed?: boolean) => void;
  onNavigateView: (view: ViewType) => void;
  currentView: ViewType;
  accentColor?: string;
  language?: LanguageCode;
  initialStepId?: string | null;
}

interface SpotlightRect {
  top: number;
  left: number;
  width: number;
  height: number;
}

interface TourStep {
  id: string;
  target: string | null;
  fallbackTarget?: string;
  requiredView?: ViewType;
  maxSpotlightHeight?: number;
  icon: React.ReactNode;
  badgeVi: string;
  badgeEn: string;
  titleVi: string;
  titleEn: string;
  descVi: string;
  descEn: string;
  tipVi?: string;
  tipEn?: string;
}

export const OnboardingTour: React.FC<OnboardingTourProps> = ({
  isOpen,
  onClose,
  onNavigateView,
  currentView,
  accentColor = '#ff2a55',
  language = 'vi',
  initialStepId = null,
}) => {
  const isVi = language === 'vi';
  const [stepIndex, setStepIndex] = useState(0);
  const [spotlightRect, setSpotlightRect] = useState<SpotlightRect | null>(null);
  const [viewport, setViewport] = useState<{ w: number; h: number }>({
    w: typeof window !== 'undefined' ? window.innerWidth : 1280,
    h: typeof window !== 'undefined' ? window.innerHeight : 820,
  });

  const steps: TourStep[] = useMemo(
    () => [
      {
        id: 'welcome',
        target: null,
        icon: <Sparkles className="w-5 h-5" style={{ color: accentColor }} />,
        badgeVi: 'CHÀO MỪNG',
        badgeEn: 'WELCOME',
        titleVi: 'Chào mừng đến với Spytify!',
        titleEn: 'Welcome to Spytify!',
        descVi:
          'Chỉ mất 30 giây để nắm trọn cách tìm nhạc đa nguồn (YouTube, SoundCloud, Audius 320k), dùng bảng bài hát TrackTable, xếp album đĩa than và nghe cùng bạn bè trên Spy Jam.',
        descEn:
          'Take a quick 30-second interactive tour covering multi-source search, TrackTable controls, Vinyl Albums, Queue reordering, and Spy Jam listening rooms.',
        tipVi: 'Mẹo: Bạn có thể nhấn mũi tên ← / → trên bàn phím để chuyển bước nhanh.',
        tipEn: 'Tip: You can use ← / → arrow keys or click step dots to navigate.',
      },
      {
        id: 'search',
        target: '[data-tour="titlebar-search"]',
        icon: <Search className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'TÌM KIẾM ĐA NGUỒN',
        badgeEn: 'MULTI-SOURCE SEARCH',
        titleVi: 'Tìm bài hát & thêm vào hàng chờ cực nhanh',
        titleEn: 'Search & Queue Tracks Instantly',
        descVi:
          'Nhấn vào thanh tìm kiếm này để tra cứu đồng thời YouTube, SoundCloud và Audius. Ngay trên kết quả tìm được, bạn có nút Phát tiếp theo (đầu hàng chờ) và Thêm vào hàng chờ.',
        descEn:
          'Search YouTube, SoundCloud, and Audius in one place. Use Play Next or Add to Queue right from the search results.',
      },
      {
        id: 'sidebar',
        target: '[data-tour="sidebar-nav"]',
        icon: <Compass className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'ĐIỀU HƯỚNG',
        badgeEn: 'NAVIGATION',
        titleVi: 'Thanh điều hướng nguồn nhạc & cộng đồng',
        titleEn: 'Music Sources & Spy Jam Navigation',
        descVi:
          'Chuyển nhanh giữa Trang chủ & Smart DJ, Spy Jam (phòng nghe & voice chat cùng bạn bè), Album của bạn, Nhạc trong máy, YouTube, SoundCloud, Audius 320k và Yêu thích.',
        descEn:
          'Switch cleanly between Home & Smart DJ, Spy Jam rooms, My Albums, Local Music, YouTube, SoundCloud, Audius 320k, and Favorites.',
      },
      {
        id: 'tracktable-toolbar',
        requiredView: 'youtube',
        target: '[data-tour="tracktable-toolbar"]',
        fallbackTarget: '[data-tour="tracktable"]',
        icon: <Search className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'CÁCH DÙNG TRACKTABLE (1/2)',
        badgeEn: 'TRACKTABLE GUIDE (1/2)',
        titleVi: 'Lọc tức thì & Sắp xếp bảng bài hát',
        titleEn: 'Filter & Sort Your TrackTable',
        descVi:
          'Trong danh sách nhạc (YouTube, SoundCloud, Audius, Nhạc máy, Yêu thích), hãy gõ vào ô "Tìm kiếm bài hát..." để lọc ngay lập tức, hoặc bấm lên tiêu đề cột TIÊU ĐỀ / NGHỆ SĨ / NGUỒN / THỜI LƯỢNG để sắp xếp.',
        descEn:
          'In any music list, type into the quick search box to filter instantaneously, or click column headers (Title, Artist, Source, Duration) to sort.',
      },
      {
        id: 'tracktable-rows',
        requiredView: 'youtube',
        target: '[data-tour="tracktable-list"]',
        fallbackTarget: '[data-tour="tracktable"]',
        maxSpotlightHeight: 280,
        icon: <MousePointerClick className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'CÁCH DÙNG TRACKTABLE (2/2)',
        badgeEn: 'TRACKTABLE GUIDE (2/2)',
        titleVi: 'Thao tác trực tiếp trên từng dòng TrackTable',
        titleEn: 'TrackTable Row Actions',
        descVi:
          'Mỗi dòng bài hát đều cho phép tương tác nhanh mà không cần rời danh sách:',
        descEn:
          'Every row in TrackTable gives you direct playback and organization controls:',
      },
      {
        id: 'albums',
        requiredView: 'albums',
        target: '[data-tour="sidebar-albums"]',
        icon: <Disc className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'ALBUM ĐĨA THAN',
        badgeEn: 'VINYL ALBUMS',
        titleVi: 'Tạo Album, đổi bìa & tải trọn bộ Offline',
        titleEn: 'Vinyl Albums & Batch Offline Downloads',
        descVi:
          'Gom bài hát thành các Album hộp đĩa than. Khi mở Album, bạn có thể kéo-thả đổi thứ tự bài, tìm bài trong Album hoặc tải xuống toàn bộ Album ở chất lượng Lossless.',
        descEn:
          'Organize songs into vinyl sleeve Albums. Inside an album, drag tracks to reorder, filter songs, or download the whole album offline.',
      },
      {
        id: 'spyjam-rail',
        requiredView: 'community',
        target: '[data-tour="spyjam-rail"]',
        fallbackTarget: '[data-tour="spyjam-root"]',
        icon: <SpyJamIcon className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (1/3) • MÁY CHỦ & BẠN BÈ',
        badgeEn: 'SPY JAM (1/3) • SERVERS & FRIENDS',
        titleVi: 'Spy Jam: Máy chủ & Tin nhắn trực tiếp',
        titleEn: 'Spy Jam: Servers & Direct Messages',
        descVi:
          'Cột trái ngoài cùng là nơi chuyển giữa Bạn bè / Tin nhắn trực tiếp (icon Spy Jam trên cùng) và các Máy chủ cộng đồng của bạn. Nhấn dấu (+) để tạo hoặc tham gia máy chủ, và kéo-thả để sắp xếp thứ tự.',
        descEn:
          'Switch between Friends & DMs (top Spy Jam icon) and your community servers. Click (+) to create or join a server, and drag icons to reorder.',
      },
      {
        id: 'spyjam-channels',
        requiredView: 'community',
        target: '[data-tour="spyjam-channels"]',
        fallbackTarget: '[data-tour="spyjam-root"]',
        icon: <Headphones className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (2/3) • KÊNH THOẠI & CHAT',
        badgeEn: 'SPY JAM (2/3) • VOICE & CHANNELS',
        titleVi: 'Kênh thoại, Kênh chat & Gọi riêng 1-1',
        titleEn: 'Voice Rooms, Channels & 1-1 Calls',
        descVi:
          'Trong từng máy chủ hoặc danh sách bạn bè, bạn có thể tương tác theo thời gian thực:',
        descEn:
          'Inside each server or DM thread, interact in real time:',
      },
      {
        id: 'spyjam-active',
        requiredView: 'community',
        target: '[data-tour="spyjam-active"]',
        fallbackTarget: '[data-tour="spyjam-stage"]',
        maxSpotlightHeight: 320,
        icon: <Users className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (3/3) • NGHE CÙNG BẠN BÈ',
        badgeEn: 'SPY JAM (3/3) • LISTEN ALONG',
        titleVi: 'Đang hoạt động & Nghe cùng bạn bè',
        titleEn: 'Active Now & Listen Along',
        descVi:
          'Xem bạn bè đang nghe bài gì theo thời gian thực và nhấn "Nghe cùng" để đồng bộ phát nhạc ngay (hệ thống tự tìm bản stream tương ứng nếu bạn chưa tải file gốc của họ).',
        descEn:
          'See what friends are listening to live and click "Listen Along" to sync playback automatically—even resolving online audio if the track is local on their device.',
      },
      {
        id: 'playerbar',
        target: '[data-tour="playerbar"]',
        icon: <ListMusic className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'THANH PHÁT NHẠC & HÀNG CHỜ',
        badgeEn: 'PLAYER BAR & QUEUE',
        titleVi: 'Làm chủ Hàng chờ, Equalizer & Karaoke',
        titleEn: 'Master Queue, Equalizer & Karaoke',
        descVi:
          'Ở thanh phát nhạc dưới đáy: mở Hàng chờ để kéo-thả sắp xếp bài sắp phát, bật Equalizer, xem lời bài hát hoặc thu gọn thành Mini Bar.',
        descEn:
          'Use the bottom Player Bar to drag-reorder your Queue, tune the Equalizer, open synced lyrics, or switch to Mini Bar.',
        tipVi: 'Bất cứ lúc nào cần xem lại, vào Cài đặt → Hệ thống → Hướng dẫn sử dụng.',
        tipEn: 'Reopen this walkthrough anytime from Settings → System → Interactive App Guide.',
      },
    ],
    [accentColor]
  );

  const activeStep = steps[stepIndex] || steps[0];

  // Reset step index cleanly when opened (supporting initialStepId)
  useEffect(() => {
    if (isOpen) {
      if (initialStepId) {
        const idx = steps.findIndex((s) => s.id === initialStepId);
        setStepIndex(idx >= 0 ? idx : 0);
      } else {
        setStepIndex(0);
      }
    }
  }, [isOpen, initialStepId, steps]);

  // Switch view automatically when the current step requires a specific view
  useEffect(() => {
    if (!isOpen) return;
    if (activeStep.requiredView && currentView !== activeStep.requiredView) {
      onNavigateView(activeStep.requiredView);
    }
  }, [isOpen, activeStep, currentView, onNavigateView]);

  // Measure target element rect cleanly
  const updateRect = useCallback(() => {
    if (!isOpen) return;
    setViewport({ w: window.innerWidth, h: window.innerHeight });

    if (!activeStep.target) {
      setSpotlightRect(null);
      return;
    }

    let el = document.querySelector(activeStep.target) as HTMLElement | null;
    if (!el && activeStep.fallbackTarget) {
      el = document.querySelector(activeStep.fallbackTarget) as HTMLElement | null;
    }

    if (!el) {
      setSpotlightRect(null);
      return;
    }

    const r = el.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) {
      setSpotlightRect(null);
      return;
    }

    const pad = 6;
    const rawTop = Math.max(4, r.top - pad);
    const rawLeft = Math.max(4, r.left - pad);
    const maxW = Math.max(60, window.innerWidth - rawLeft - 4);
    const maxH = Math.max(40, window.innerHeight - rawTop - 4);
    const clampedHeight = activeStep.maxSpotlightHeight
      ? Math.min(r.height + pad * 2, activeStep.maxSpotlightHeight, maxH)
      : Math.min(r.height + pad * 2, maxH);

    setSpotlightRect({
      top: rawTop,
      left: rawLeft,
      width: Math.min(r.width + pad * 2, maxW),
      height: clampedHeight,
    });
  }, [isOpen, activeStep]);

  useEffect(() => {
    if (!isOpen) return;
    updateRect();
    const t1 = window.setTimeout(updateRect, 60);
    const t2 = window.setTimeout(updateRect, 200);
    const t3 = window.setTimeout(updateRect, 450);
    const t4 = window.setTimeout(updateRect, 950);
    const t5 = window.setTimeout(updateRect, 1600);

    window.addEventListener('resize', updateRect);
    window.addEventListener('scroll', updateRect, true);

    return () => {
      window.clearTimeout(t1);
      window.clearTimeout(t2);
      window.clearTimeout(t3);
      window.clearTimeout(t4);
      window.clearTimeout(t5);
      window.removeEventListener('resize', updateRect);
      window.removeEventListener('scroll', updateRect, true);
    };
  }, [isOpen, stepIndex, currentView, updateRect]);

  const handleNext = useCallback(() => {
    if (stepIndex < steps.length - 1) {
      setStepIndex((i) => i + 1);
    } else {
      onClose(true);
    }
  }, [stepIndex, steps.length, onClose]);

  const handlePrev = useCallback(() => {
    if (stepIndex > 0) {
      setStepIndex((i) => i - 1);
    }
  }, [stepIndex]);

  // Keyboard navigation
  useEffect(() => {
    if (!isOpen) return;
    const onKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const isTypingInInput =
        target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA');

      if (e.key === 'Escape') {
        e.preventDefault();
        onClose(false);
        return;
      }
      if (isTypingInInput) return;

      if (e.key === 'ArrowRight' || e.key === 'Enter') {
        e.preventDefault();
        handleNext();
      } else if (e.key === 'ArrowLeft') {
        e.preventDefault();
        handlePrev();
      }
    };

    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isOpen, handleNext, handlePrev, onClose]);

  const handleTryFocusTrackTableSearch = () => {
    const input = document.querySelector('[data-tour="tracktable-search-input"]') as HTMLInputElement | null;
    if (input) {
      input.focus();
      input.select();
    }
  };

  const handleOpenSpyJamFriendsTab = () => {
    const btn = document.querySelector('[data-tour="spyjam-friends-btn"]') as HTMLButtonElement | null;
    if (btn) {
      btn.click();
      window.setTimeout(updateRect, 120);
    }
  };

  const isSpyJamStep = activeStep.id.startsWith('spyjam-');
  const hasSpyJamSessionDom =
    typeof document !== 'undefined' && Boolean(document.querySelector('[data-tour="spyjam-rail"]'));

  if (!isOpen) return null;

  // Smart tooltip positioning around spotlightRect
  const cardWidth = Math.min(400, viewport.w - 32);
  const estimatedCardHeight =
    activeStep.id === 'tracktable-rows' || activeStep.id === 'spyjam-channels' ? 320 : 255;
  const margin = 16;
  const gap = 14;

  let cardStyle: React.CSSProperties;
  if (!spotlightRect) {
    cardStyle = {
      top: '50%',
      left: '50%',
      transform: 'translate(-50%, -50%)',
      width: `${Math.min(440, viewport.w - 32)}px`,
    };
  } else {
    const spaceBelow = viewport.h - (spotlightRect.top + spotlightRect.height);
    const spaceAbove = spotlightRect.top;
    const spaceRight = viewport.w - (spotlightRect.left + spotlightRect.width);

    let top: number;
    let left: number;

    if (spaceBelow >= estimatedCardHeight + gap + margin) {
      top = spotlightRect.top + spotlightRect.height + gap;
      left = spotlightRect.left + spotlightRect.width / 2 - cardWidth / 2;
    } else if (spaceAbove >= estimatedCardHeight + gap + margin) {
      top = spotlightRect.top - estimatedCardHeight - gap;
      left = spotlightRect.left + spotlightRect.width / 2 - cardWidth / 2;
    } else if (spaceRight >= cardWidth + gap + margin) {
      top = spotlightRect.top + 8;
      left = spotlightRect.left + spotlightRect.width + gap;
    } else {
      top = Math.max(margin, viewport.h - estimatedCardHeight - margin);
      left = Math.max(margin, viewport.w / 2 - cardWidth / 2);
    }

    top = Math.max(margin, Math.min(viewport.h - estimatedCardHeight - margin, top));
    left = Math.max(margin, Math.min(viewport.w - cardWidth - margin, left));

    cardStyle = {
      top: `${Math.round(top)}px`,
      left: `${Math.round(left)}px`,
      width: `${cardWidth}px`,
    };
  }

  const contrastText = getContrastTextColor(accentColor);

  return (
    <div className="fixed inset-0 z-[10000] pointer-events-none select-none">
      {/* Dark backdrop with SVG spotlight cutout */}
      <svg className="fixed inset-0 w-full h-full pointer-events-none">
        <defs>
          <mask id="spytify-onboarding-mask">
            <rect x="0" y="0" width="100%" height="100%" fill="white" />
            {spotlightRect && (
              <rect
                x={spotlightRect.left}
                y={spotlightRect.top}
                width={spotlightRect.width}
                height={spotlightRect.height}
                rx={14}
                ry={14}
                fill="black"
              />
            )}
          </mask>
        </defs>
        <rect
          x="0"
          y="0"
          width="100%"
          height="100%"
          fill="rgba(0, 0, 0, 0.74)"
          mask="url(#spytify-onboarding-mask)"
        />
      </svg>

      {/* Spotlight border highlight ring */}
      {spotlightRect && (
        <div
          className="fixed rounded-[14px] pointer-events-none transition-all duration-300 ease-out"
          style={{
            top: spotlightRect.top,
            left: spotlightRect.left,
            width: spotlightRect.width,
            height: spotlightRect.height,
            border: `2px solid ${accentColor}`,
            boxShadow: `0 0 0 4px ${accentColor}28, 0 0 28px ${accentColor}40`,
          }}
        />
      )}

      {/* Interactive Guide Card */}
      <div
        style={cardStyle}
        className="fixed pointer-events-auto rounded-2xl bg-[#111116]/95 backdrop-blur-xl border border-white/[0.12] shadow-[0_24px_64px_rgba(0,0,0,0.85)] p-5 text-white transition-all duration-300 ease-out"
      >
        {/* Card Header */}
        <div className="flex items-start justify-between gap-3 mb-2.5">
          <div className="flex items-center gap-2.5 min-w-0">
            <div
              className="w-8 h-8 rounded-xl flex items-center justify-center border border-white/10 shrink-0"
              style={{ backgroundColor: `${accentColor}1c` }}
            >
              {activeStep.icon}
            </div>
            <span
              className="text-[10px] font-mono font-bold tracking-wider uppercase truncate"
              style={{ color: accentColor }}
            >
              {isVi
                ? `BƯỚC ${stepIndex + 1} / ${steps.length} • ${activeStep.badgeVi}`
                : `STEP ${stepIndex + 1} / ${steps.length} • ${activeStep.badgeEn}`}
            </span>
          </div>
          <button
            type="button"
            onClick={() => onClose(false)}
            title={isVi ? 'Đóng hướng dẫn' : 'Close tour'}
            className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.08] transition-colors cursor-pointer shrink-0"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <h3 className="text-[15px] font-bold text-white tracking-tight leading-snug mb-1.5">
          {isVi ? activeStep.titleVi : activeStep.titleEn}
        </h3>

        <p className="text-xs text-zinc-300 leading-relaxed">
          {isVi ? activeStep.descVi : activeStep.descEn}
        </p>

        {/* Interactive action button on TrackTable toolbar step */}
        {activeStep.id === 'tracktable-toolbar' && (
          <div className="mt-3">
            <button
              type="button"
              onClick={handleTryFocusTrackTableSearch}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-[11px] font-semibold bg-white/[0.08] hover:bg-white/[0.14] text-white border border-white/[0.12] transition-colors cursor-pointer"
            >
              <Search className="w-3.5 h-3.5" style={{ color: accentColor }} />
              <span>{isVi ? 'Thử gõ tìm kiếm ngay' : 'Try typing in search box'}</span>
            </button>
          </div>
        )}

        {/* Visual Mini-Legend for TrackTable Row Controls */}
        {activeStep.id === 'tracktable-rows' && (
          <div className="mt-3 p-2.5 rounded-xl bg-white/[0.04] border border-white/[0.08] space-y-1.5 text-[11px] text-zinc-300">
            <div className="flex items-center gap-2">
              <Play className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
              <span>
                {isVi
                  ? 'Nhấn vào bài hát để phát / tạm dừng ngay'
                  : 'Click any track row to play / pause immediately'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <GripVertical className="w-3.5 h-3.5 text-zinc-400 shrink-0" />
              <span>
                {isVi
                  ? 'Kéo-thả đổi thứ tự (Nhạc máy, Album & Hàng chờ)'
                  : 'Drag handle to reorder (Local, Albums & Queue)'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <FolderPlus className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <Heart className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
              <Download className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span>
                {isVi
                  ? 'Thêm vào Album · Yêu thích · Tải Lossless'
                  : 'Add to Album · Favorite · Download Lossless'}
              </span>
            </div>
          </div>
        )}

        {/* Interactive action button on Spy Jam Rail step */}
        {activeStep.id === 'spyjam-rail' && hasSpyJamSessionDom && (
          <div className="mt-3">
            <button
              type="button"
              onClick={handleOpenSpyJamFriendsTab}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-[11px] font-semibold bg-white/[0.08] hover:bg-white/[0.14] text-white border border-white/[0.12] transition-colors cursor-pointer"
            >
              <SpyJamIcon className="w-3.5 h-3.5" style={{ color: accentColor }} />
              <span>{isVi ? 'Mở Bạn bè & Tin nhắn trực tiếp' : 'Open Friends & Direct Messages'}</span>
            </button>
          </div>
        )}

        {/* Visual Mini-Legend for Spy Jam Channels & Calls */}
        {activeStep.id === 'spyjam-channels' && (
          <div className="mt-3 p-2.5 rounded-xl bg-white/[0.04] border border-white/[0.08] space-y-1.5 text-[11px] text-zinc-300">
            <div className="flex items-center gap-2">
              <Headphones className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
              <span>
                {isVi
                  ? 'Phòng thoại LiveKit hỗ trợ Mic, Camera & Chia sẻ màn hình'
                  : 'LiveKit Voice Rooms with Mic, Camera & Screen Share'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <MessageSquare className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <span>
                {isVi
                  ? 'Kênh chat hỗ trợ gửi thẻ bài hát phát ngay & lệnh /'
                  : 'Text chat with playable track embeds & / commands'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <Radio className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span>
                {isVi
                  ? 'Bot DJ 24/7 & gọi riêng 1-1 ngay trong Tin nhắn trực tiếp'
                  : '24/7 DJ Radio Bots & private 1-1 calls in DMs'}
              </span>
            </div>
          </div>
        )}

        {/* Guest login note when Spy Jam gate is shown */}
        {isSpyJamStep && !hasSpyJamSessionDom && (
          <p className="mt-2.5 text-[11px] text-amber-300/90 bg-amber-500/10 border border-amber-500/25 rounded-lg px-2.5 py-1.5">
            {isVi
              ? 'Đăng nhập tài khoản để mở khóa đầy đủ Máy chủ, Phòng thoại và Nghe cùng trên Spy Jam.'
              : 'Sign in to unlock live Servers, Voice Rooms, and Listen Along in Spy Jam.'}
          </p>
        )}

        {/* Optional Tip */}
        {(activeStep.tipVi || activeStep.tipEn) && (
          <p className="mt-2.5 text-[11px] text-zinc-400 bg-white/[0.03] border border-white/[0.06] rounded-lg px-2.5 py-1.5">
            {isVi ? activeStep.tipVi : activeStep.tipEn}
          </p>
        )}

        {/* Footer: Progress Dots & Navigation Buttons */}
        <div className="mt-4 pt-3 border-t border-white/[0.08] flex items-center justify-between gap-3">
          {/* Interactive step dots */}
          <div className="flex items-center gap-1.5">
            {steps.map((s, idx) => {
              const isCurrent = idx === stepIndex;
              return (
                <button
                  key={s.id}
                  type="button"
                  onClick={() => setStepIndex(idx)}
                  aria-label={`Step ${idx + 1}`}
                  className="h-1.5 rounded-full transition-all cursor-pointer"
                  style={{
                    width: isCurrent ? '18px' : '6px',
                    backgroundColor: isCurrent ? accentColor : 'rgba(255,255,255,0.22)',
                  }}
                />
              );
            })}
          </div>

          <div className="flex items-center gap-2">
            {stepIndex > 0 ? (
              <button
                type="button"
                onClick={handlePrev}
                className="px-2.5 py-1.5 rounded-lg text-xs font-medium bg-white/[0.06] hover:bg-white/[0.12] text-zinc-200 transition-colors cursor-pointer inline-flex items-center gap-1"
              >
                <ArrowLeft className="w-3.5 h-3.5" />
                <span>{isVi ? 'Trước' : 'Back'}</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={() => onClose(false)}
                className="px-2.5 py-1.5 rounded-lg text-xs font-medium text-zinc-400 hover:text-white transition-colors cursor-pointer"
              >
                {isVi ? 'Bỏ qua' : 'Skip'}
              </button>
            )}

            <button
              type="button"
              onClick={handleNext}
              style={{
                backgroundColor: accentColor,
                color: contrastText,
              }}
              className="px-3.5 py-1.5 rounded-lg text-xs font-bold transition-all hover:opacity-90 cursor-pointer inline-flex items-center gap-1.5 shadow-md"
            >
              {stepIndex === steps.length - 1 ? (
                <>
                  <Check className="w-3.5 h-3.5 stroke-[2.5]" />
                  <span>{isVi ? 'Hoàn tất & Nghe nhạc ngay' : 'Done & Start Listening'}</span>
                </>
              ) : stepIndex === 0 ? (
                <>
                  <span>{isVi ? 'Bắt đầu hướng dẫn' : 'Start Tour'}</span>
                  <ArrowRight className="w-3.5 h-3.5" />
                </>
              ) : (
                <>
                  <span>{isVi ? 'Tiếp theo' : 'Next'}</span>
                  <ArrowRight className="w-3.5 h-3.5" />
                </>
              )}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
