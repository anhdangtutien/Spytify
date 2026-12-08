import React, { useEffect, useLayoutEffect, useMemo, useState, useCallback, useRef } from 'react';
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
  AudioLines,
  RotateCw,
  Mic2,
  Sliders,
  Pin,
  Tv,
  Monitor,
} from 'lucide-react';
import { SpyJamIcon } from './Icons';
import { ViewType } from '../types';
import { LanguageCode } from '../locales/i18n';
import { getContrastTextColor } from '../utils/trackUtils';

export const ONBOARDING_COMPLETED_KEY = 'spytify_onboarding_completed';
export const ONBOARDING_AUTO_SHOW_KEY = 'spytify_onboarding_auto_show';
export const ONBOARDING_SEEN_VERSION_KEY = 'spytify_onboarding_seen_version';

interface OnboardingTourProps {
  isOpen: boolean;
  onClose: (completed?: boolean) => void;
  onNavigateView: (view: ViewType) => void;
  currentView: ViewType;
  accentColor?: string;
  language?: LanguageCode;
  initialStepId?: string | null;
  onSetQueueOpen?: (open: boolean) => void;
  recommendMode?: 'fresh' | 'mix' | 'off';
  onCycleRecommendMode?: () => void;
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
  requiresQueueOpen?: boolean;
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
  onSetQueueOpen,
  recommendMode = 'fresh',
  onCycleRecommendMode,
}) => {
  const isVi = language === 'vi';
  const [stepIndex, setStepIndex] = useState(0);
  const [spotlightRect, setSpotlightRect] = useState<SpotlightRect | null>(null);
  const [cardHeight, setCardHeight] = useState(280);
  const cardRef = useRef<HTMLDivElement>(null);
  const tourOpenedQueueRef = useRef(false);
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
          'Ứng dụng gồm 2 không gian chính: Trình phát nhạc Spytify (tìm nhạc đa nguồn, Smart DJ, bảng TrackTable, tải Lossless Offline, Album đĩa than) và Cộng đồng Spy Jam (phòng thoại, chat, Nghe cùng bạn bè).',
        descEn:
          'Spytify combines two workspaces: the Spytify Music Player (multi-source search, Smart DJ, TrackTable, Offline Lossless, Vinyl Albums) and Spy Jam Community (voice rooms, chat, Listen Along).',
        tipVi: 'Mẹo: Bạn có thể bấm phím ← / → hoặc click thẳng các chấm bên dưới để chuyển bước.',
        tipEn: 'Tip: Use ← / → keys or click the step dots below to jump between steps.',
      },
      {
        id: 'home-smartdj',
        requiredView: 'library',
        target: '[data-tour="home-smartdj"]',
        maxSpotlightHeight: 330,
        icon: <AudioLines className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'TRANG CHỦ & SMART DJ',
        badgeEn: 'HOME & SMART DJ',
        titleVi: 'Trang chủ & Khám phá âm nhạc cùng Smart DJ',
        titleEn: 'Home & Smart DJ Music Discovery',
        descVi:
          'Màn hình chính tổng hợp bảng xếp hạng nổi bật (US/UK, J-Pop, K-Pop, V-Pop) và nghệ sĩ đề xuất. Nhấn vào bài hát hoặc nghệ sĩ để phát và tự động tạo luồng gợi ý Smart DJ.',
        descEn:
          'Explore curated trending charts (US/UK, J-Pop, K-Pop, V-Pop) and featured artists. Click any track or artist to start playing with Smart DJ recommendations.',
      },
      {
        id: 'search',
        target: '[data-tour="titlebar-search"]',
        icon: <Search className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'TÌM KIẾM ĐA NGUỒN',
        badgeEn: 'MULTI-SOURCE SEARCH',
        titleVi: 'Tìm kiếm toàn cục & đưa thẳng vào Hàng chờ',
        titleEn: 'Global Search & Instant Queue Actions',
        descVi:
          'Gõ tên bài hát, nghệ sĩ hoặc dán link YouTube vào thanh tìm kiếm này để tra cứu đồng thời YouTube, SoundCloud và Audius. Kết quả tìm được có sẵn nút Phát tiếp theo (đầu hàng chờ) và Thêm vào hàng chờ.',
        descEn:
          'Search YouTube, SoundCloud, and Audius together—or paste a direct YouTube link. Every result offers Play Next and Add to Queue buttons.',
      },
      {
        id: 'sidebar',
        target: '[data-tour="sidebar-nav"]',
        icon: <Compass className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'ĐIỀU HƯỚNG & THƯ VIỆN',
        badgeEn: 'NAVIGATION & LIBRARY',
        titleVi: 'Chuyển đổi nguồn nhạc & chọn thư mục máy',
        titleEn: 'Switch Sources & Local Library Folder',
        descVi:
          'Thanh bên giúp chuyển nhanh giữa Trang chủ & Smart DJ, Tìm kiếm, Spy Jam, Album của bạn, Nhạc trong máy (bấm dấu + cạnh mục Thư viện để thêm thư mục nhạc), YouTube, SoundCloud, Audius 320k và Yêu thích.',
        descEn:
          'Switch between Home & Smart DJ, Search, Spy Jam, My Albums, Local Music (click + next to Library to pick your local folder), YouTube, SoundCloud, Audius 320k, and Favorites.',
      },
      {
        id: 'tracktable-toolbar',
        requiredView: 'youtube',
        target: '[data-tour="tracktable-toolbar"]',
        fallbackTarget: '[data-tour="tracktable"]',
        icon: <Search className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'TRACKTABLE (1/2) • LỌC & SẮP XẾP',
        badgeEn: 'TRACKTABLE (1/2) • FILTER & SORT',
        titleVi: 'Lọc nhanh & Sắp xếp bảng bài hát bằng Rust',
        titleEn: 'Instant Filtering & Native Rust Sorting',
        descVi:
          'Trong danh sách phát (YouTube, SoundCloud, Audius, Nhạc máy, Yêu thích), hãy gõ vào ô "Tìm kiếm bài hát..." để lọc tức thì. Bấm tiêu đề cột TIÊU ĐỀ / NGHỆ SĨ / NGUỒN / THỜI LƯỢNG để sắp xếp, hoặc bấm # / thẻ Rust ✕ để về thứ tự gốc.',
        descEn:
          'Type into "Search tracks..." to filter live. Click column headers (Title, Artist, Source, Duration) to sort natively, and click # or the reset pill to restore original order.',
      },
      {
        id: 'tracktable-rows',
        requiredView: 'youtube',
        target: '[data-tour="tracktable-list"]',
        fallbackTarget: '[data-tour="tracktable"]',
        maxSpotlightHeight: 280,
        icon: <MousePointerClick className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'TRACKTABLE (2/2) • THAO TÁC TỪNG BÀI',
        badgeEn: 'TRACKTABLE (2/2) • ROW ACTIONS',
        titleVi: 'Tương tác trực tiếp trên từng dòng TrackTable',
        titleEn: 'Direct TrackTable Row Controls',
        descVi:
          'Mỗi dòng bài hát trong TrackTable có đầy đủ các thao tác nhanh:',
        descEn:
          'Each row in TrackTable gives you direct playback and organization actions:',
      },
      {
        id: 'queue-smartdj',
        requiresQueueOpen: true,
        target: '[data-tour="queue-smartdj-controls"]',
        fallbackTarget: '[data-tour="queue-drawer"]',
        icon: <AudioLines className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'HÀNG ĐỢI & CHẾ ĐỘ SMART DJ',
        badgeEn: 'QUEUE & SMART DJ MODES',
        titleVi: 'Danh sách phát Hàng đợi & Bật/Tắt Smart DJ',
        titleEn: 'Playing Queue & Smart DJ Mode Switcher',
        descVi:
          'Ở ngăn kéo Hàng đợi & Smart DJ, bấm nút chế độ trên góc phải để chuyển vòng qua 3 chế độ tự động nối bài, bấm nút xoay để làm mới gợi ý, lọc nguồn phát hoặc kéo-thả sắp xếp thứ tự bài hát:',
        descEn:
          'Use the Queue drawer header button to cycle Smart DJ auto-play modes, refresh picks, filter sources, or drag-reorder upcoming tracks:',
      },
      {
        id: 'albums',
        requiredView: 'albums',
        target: '[data-tour="albums-view"]',
        fallbackTarget: '[data-tour="sidebar-albums"]',
        maxSpotlightHeight: 340,
        icon: <Disc className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'ALBUM HỘP ĐĨA THAN',
        badgeEn: 'VINYL ALBUM COLLECTION',
        titleVi: 'Tạo Album, đổi bìa & tải trọn bộ Offline',
        titleEn: 'Create Albums, Customize Covers & Download Offline',
        descVi:
          'Bấm "+ Tạo Album mới" để gom bài hát hoặc "Nhập YT / Spotify / SoundCloud" để kéo thẳng playlist vào thư viện. Rê chuột vào bìa vuông để mở hiệu ứng hộp đĩa than 3 tầng; mở chi tiết Album để kéo-thả đổi vị trí bài, đổi ảnh bìa, lọc bài hoặc tải toàn bộ Album Lossless.',
        descEn:
          'Click "+ Create New Album" to organize tracks or "Import YT / Spotify / SoundCloud" to pull playlists straight in. Hover any square cover for the 3-layer vinyl stack effect, and open an album to reorder songs, edit art, or batch-download Lossless.',
      },
      {
        id: 'playerbar',
        target: '[data-tour="playerbar"]',
        icon: <ListMusic className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'THANH PHÁT NHẠC & TIỆN ÍCH',
        badgeEn: 'PLAYER BAR & UTILITIES',
        titleVi: 'Equalizer, Karaoke, MV YouTube & Mini Player',
        titleEn: 'Equalizer, Karaoke, YouTube MV & Mini Player',
        descVi:
          'Bên phải thanh phát nhạc dưới đáy có đủ công cụ: bật bộ chỉnh âm Equalizer, xem lời Karaoke đồng bộ, mở Hàng đợi & Smart DJ, ghim Mini Player nổi, hoặc bấm trực tiếp nhãn "YT STREAM" để mở/thu nhỏ cửa sổ Video MV.',
        descEn:
          'On the bottom Player Bar: open Equalizer, synced Karaoke lyrics, Playing Queue, pin Floating Mini Player, or click the "YT STREAM" badge to toggle Desktop Music Video.',
      },
      {
        id: 'spyjam-rail',
        requiredView: 'community',
        target: '[data-tour="spyjam-rail"]',
        fallbackTarget: '[data-tour="spyjam-root"]',
        icon: <SpyJamIcon className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (1/3) • MÁY CHỦ & BẠN BÈ',
        badgeEn: 'SPY JAM (1/3) • SERVERS & FRIENDS',
        titleVi: 'Spy Jam: Thanh Máy chủ & Tin nhắn trực tiếp (DM)',
        titleEn: 'Spy Jam: Server Rail & Direct Messages',
        descVi:
          'Nút Spy Jam trên cùng mở danh sách Bạn bè & Tin nhắn trực tiếp (DM). Bấm dấu (+) cuối thanh để tạo hoặc tham gia máy chủ mới; có thể kéo-thả sắp xếp vị trí máy chủ và chuột phải để tắt thông báo.',
        descEn:
          'Top Spy Jam button opens Friends & DMs. Click (+) at the bottom to create or join servers; drag icons to reorder and right-click for notification options.',
      },
      {
        id: 'spyjam-channels',
        requiredView: 'community',
        target: '[data-tour="spyjam-channels"]',
        fallbackTarget: '[data-tour="spyjam-root"]',
        icon: <Headphones className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (2/3) • KÊNH CHAT & PHÒNG THOẠI',
        badgeEn: 'SPY JAM (2/3) • CHANNELS & VOICE',
        titleVi: 'Kênh thoại, Chia sẻ màn hình, Bot DJ & Gọi 1-1',
        titleEn: 'Voice Rooms, Screen Share, DJ Bots & 1-1 Calls',
        descVi:
          'Trong từng Máy chủ hoặc mục Bạn bè & Tin nhắn trực tiếp, bạn có đầy đủ các công cụ giao tiếp thời gian thực:',
        descEn:
          'Inside Servers or Direct Messages, communicate and listen together in real time:',
      },
      {
        id: 'spyjam-active',
        requiredView: 'community',
        target: '[data-tour="spyjam-active"]',
        fallbackTarget: '[data-tour="spyjam-stage"]',
        maxSpotlightHeight: 340,
        icon: <Users className="w-4 h-4" style={{ color: accentColor }} />,
        badgeVi: 'SPY JAM (3/3) • ĐANG HOẠT ĐỘNG & NGHE CÙNG',
        badgeEn: 'SPY JAM (3/3) • ACTIVE NOW & LISTEN ALONG',
        titleVi: 'Xem hồ sơ, Trạng thái nhạc & Nghe cùng bạn bè',
        titleEn: 'Profiles, Live Status & Listen Along',
        descVi:
          'Cột bên phải hiển thị Thành viên / Đang hoạt động kèm bài hát họ đang mở. Bấm vào thành viên để xem Hồ sơ & Banner, hoặc nhấn "Nghe cùng" để đồng bộ nghe chung tức thì (tự tìm bản stream online nếu bài đó là file Lossless trên máy bạn bè).',
        descEn:
          'Check live member activity and currently playing tracks on the right. Click a friend for their profile card, or press "Listen Along" to sync playback—even resolving online audio if their track is local Lossless.',
        tipVi: 'Cần mở lại hướng dẫn bất cứ lúc nào? Vào Cài đặt → Hệ thống → Hướng dẫn sử dụng.',
        tipEn: 'Need a refresher later? Open Settings → System → Interactive App Guide anytime.',
      },
    ],
    [accentColor]
  );

  const activeStep = steps[stepIndex] || steps[0];

  const finishClose = useCallback(
    (completed: boolean) => {
      if (tourOpenedQueueRef.current) {
        onSetQueueOpen?.(false);
        tourOpenedQueueRef.current = false;
      }
      onClose(completed);
    },
    [onClose, onSetQueueOpen]
  );

  // Reset step index when opened (supporting initialStepId) and clean up queue if closed externally
  useEffect(() => {
    if (isOpen) {
      if (initialStepId) {
        const idx = steps.findIndex((s) => s.id === initialStepId);
        setStepIndex(idx >= 0 ? idx : 0);
      } else {
        setStepIndex(0);
      }
    } else if (tourOpenedQueueRef.current) {
      onSetQueueOpen?.(false);
      tourOpenedQueueRef.current = false;
    }
  }, [isOpen, initialStepId, steps, onSetQueueOpen]);

  // Synchronize required view and Queue drawer visibility for current step
  useEffect(() => {
    if (!isOpen) return;

    if (activeStep.requiredView && currentView !== activeStep.requiredView) {
      onNavigateView(activeStep.requiredView);
    }

    if (activeStep.requiresQueueOpen) {
      tourOpenedQueueRef.current = true;
      onSetQueueOpen?.(true);
    } else if (tourOpenedQueueRef.current) {
      tourOpenedQueueRef.current = false;
      onSetQueueOpen?.(false);
    }
  }, [isOpen, activeStep, currentView, onNavigateView, onSetQueueOpen]);

  // Measure actual card height after render for collision-free placement
  useLayoutEffect(() => {
    if (!isOpen || !cardRef.current) return;
    const h = cardRef.current.getBoundingClientRect().height;
    if (h > 40) {
      setCardHeight(Math.ceil(h));
    }
  }, [isOpen, stepIndex, recommendMode, currentView]);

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
      finishClose(true);
    }
  }, [stepIndex, steps.length, finishClose]);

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
        finishClose(false);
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
  }, [isOpen, handleNext, handlePrev, finishClose]);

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
      window.setTimeout(updateRect, 140);
    }
  };

  const isSpyJamStep = activeStep.id.startsWith('spyjam-');
  const hasSpyJamSessionDom =
    typeof document !== 'undefined' && Boolean(document.querySelector('[data-tour="spyjam-rail"]'));

  if (!isOpen) return null;

  // Smart 4-side tooltip positioning using measured cardHeight
  const cardWidth = Math.min(420, viewport.w - 32);
  const estimatedCardHeight = Math.max(220, cardHeight);
  const margin = 16;
  const gap = 14;

  let cardStyle: React.CSSProperties;
  if (!spotlightRect) {
    cardStyle = {
      top: '50%',
      left: '50%',
      transform: 'translate(-50%, -50%)',
      width: `${Math.min(450, viewport.w - 32)}px`,
    };
  } else {
    const spaceBelow = viewport.h - (spotlightRect.top + spotlightRect.height);
    const spaceAbove = spotlightRect.top;
    const spaceLeft = spotlightRect.left;
    const spaceRight = viewport.w - (spotlightRect.left + spotlightRect.width);
    const spotlightCenterX = spotlightRect.left + spotlightRect.width / 2;
    const isRightAnchored = spotlightCenterX > viewport.w * 0.55;

    let top: number;
    let left: number;

    if (isRightAnchored && spaceLeft >= cardWidth + gap + margin) {
      top = spotlightRect.top + 8;
      left = spotlightRect.left - cardWidth - gap;
    } else if (spaceBelow >= estimatedCardHeight + gap + margin) {
      top = spotlightRect.top + spotlightRect.height + gap;
      left = spotlightCenterX - cardWidth / 2;
    } else if (spaceAbove >= estimatedCardHeight + gap + margin) {
      top = spotlightRect.top - estimatedCardHeight - gap;
      left = spotlightCenterX - cardWidth / 2;
    } else if (spaceRight >= cardWidth + gap + margin) {
      top = spotlightRect.top + 8;
      left = spotlightRect.left + spotlightRect.width + gap;
    } else if (spaceLeft >= cardWidth + gap + margin) {
      top = spotlightRect.top + 8;
      left = spotlightRect.left - cardWidth - gap;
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
  const modeLabel =
    recommendMode === 'fresh'
      ? 'FRESH'
      : recommendMode === 'mix'
      ? 'MIX'
      : isVi
      ? 'Tắt'
      : 'Off';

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
        ref={cardRef}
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
          <div className="flex items-center gap-1 shrink-0">
            {stepIndex < steps.length - 1 && (
              <button
                type="button"
                onClick={() => finishClose(false)}
                className="h-7 px-2.5 rounded-lg text-[11px] font-medium text-zinc-400 hover:text-white hover:bg-white/[0.08] transition-colors cursor-pointer"
              >
                {isVi ? 'Bỏ qua' : 'Skip'}
              </button>
            )}
            <button
              type="button"
              onClick={() => finishClose(false)}
              title={isVi ? 'Đóng hướng dẫn' : 'Close tour'}
              className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.08] transition-colors cursor-pointer shrink-0"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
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
                  ? 'Nắm kéo đổi thứ tự trực tiếp (ở tab Nhạc trong máy)'
                  : 'Drag grip handle to reorder directly (in Local Music)'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <Download className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span>
                {isVi
                  ? 'Tải về máy ở chất lượng Lossless để nghe Offline'
                  : 'Download Lossless offline copy (shows green check)'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <FolderPlus className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <Heart className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
              <span>
                {isVi
                  ? 'Thêm vào Album hoặc lưu vào danh sách Yêu thích'
                  : 'Add to Album or save to Favorites'}
              </span>
            </div>
          </div>
        )}

        {/* Interactive Smart DJ Mode Switcher & Legend in Queue step */}
        {activeStep.id === 'queue-smartdj' && (
          <div className="mt-3 p-2.5 rounded-xl bg-white/[0.04] border border-white/[0.08] space-y-2 text-[11px] text-zinc-300">
            <div className="space-y-1">
              <div className="flex items-center gap-1.5">
                <span className="px-1.5 py-0.5 rounded bg-white/10 text-white font-semibold text-[10px]">
                  FRESH
                </span>
                <span>
                  {isVi
                    ? 'Tự động nối tiếp bài mới mẻ, hạn chế trùng nghệ sĩ.'
                    : 'Auto-plays fresh discovery tracks with diverse artists.'}
                </span>
              </div>
              <div className="flex items-center gap-1.5">
                <span className="px-1.5 py-0.5 rounded bg-white/10 text-white font-semibold text-[10px]">
                  MIX
                </span>
                <span>
                  {isVi
                    ? 'Phối trộn nhạc hợp gu quen thuộc với các gợi ý mới.'
                    : 'Blends familiar favorites with matching recommendations.'}
                </span>
              </div>
              <div className="flex items-center gap-1.5">
                <span className="px-1.5 py-0.5 rounded bg-white/5 text-zinc-400 font-semibold text-[10px]">
                  {isVi ? 'TẮT' : 'OFF'}
                </span>
                <span>
                  {isVi
                    ? 'Dừng phát khi hết bài trong Hàng đợi hiện tại.'
                    : 'Stops playback cleanly when the current queue finishes.'}
                </span>
              </div>
            </div>

            {onCycleRecommendMode && (
              <div className="pt-2 border-t border-white/[0.08] flex items-center justify-between gap-2">
                <span className="text-zinc-400">
                  {isVi ? 'Đang chọn:' : 'Current mode:'}{' '}
                  <strong className="text-white">{modeLabel}</strong>
                </span>
                <button
                  type="button"
                  onClick={onCycleRecommendMode}
                  className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-white/[0.08] hover:bg-white/[0.15] text-white border border-white/[0.14] transition-colors cursor-pointer"
                >
                  <RotateCw className="w-3 h-3" style={{ color: accentColor }} />
                  <span>{isVi ? 'Đổi chế độ Smart DJ thử' : 'Try switching mode'}</span>
                </button>
              </div>
            )}
          </div>
        )}

        {/* Visual Mini-Legend for PlayerBar quick tools */}
        {activeStep.id === 'playerbar' && (
          <div className="mt-3 p-2.5 rounded-xl bg-white/[0.04] border border-white/[0.08] grid grid-cols-2 gap-1.5 text-[11px] text-zinc-300">
            <div className="flex items-center gap-1.5">
              <Sliders className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
              <span>Equalizer</span>
            </div>
            <div className="flex items-center gap-1.5">
              <Mic2 className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <span>{isVi ? 'Karaoke & Lời' : 'Karaoke Lyrics'}</span>
            </div>
            <div className="flex items-center gap-1.5">
              <ListMusic className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <span>{isVi ? 'Hàng đợi & Smart DJ' : 'Queue & Smart DJ'}</span>
            </div>
            <div className="flex items-center gap-1.5">
              <Pin className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              <span>Mini Player</span>
            </div>
            <div className="col-span-2 flex items-center gap-1.5 pt-0.5 text-zinc-400">
              <Tv className="w-3.5 h-3.5 text-rose-400 shrink-0" />
              <span>
                {isVi
                  ? 'Bấm nhãn YT STREAM để bật/thu nhỏ Video MV khi đang phát YouTube'
                  : 'Click YT STREAM badge to toggle Desktop Music Video'}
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
                  ? 'Phòng thoại LiveKit hỗ trợ Mic, Camera & tắt/bật tai nghe ở đáy cột'
                  : 'LiveKit Voice Rooms with Mic, Camera & bottom audio bar'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <Monitor className="w-3.5 h-3.5 text-sky-400 shrink-0" />
              <span>
                {isVi
                  ? 'Chia sẻ màn hình 30/60fps cùng âm thanh mượt trong phòng'
                  : 'Smooth 30/60fps screen sharing inside voice rooms'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <MessageSquare className="w-3.5 h-3.5 text-zinc-300 shrink-0" />
              <span>
                {isVi
                  ? 'Kênh chat gửi thẻ bài hát nghe ngay & gọi lệnh /'
                  : 'Text chat with playable track embeds & / commands'}
              </span>
            </div>
            <div className="flex items-center gap-2">
              <Radio className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span>
                {isVi
                  ? 'Bot DJ phát nhạc 24/7 & gọi riêng 1-1 ngay trong DM'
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
          <div className="flex items-center gap-1 flex-wrap">
            {steps.map((s, idx) => {
              const isCurrent = idx === stepIndex;
              return (
                <button
                  key={s.id}
                  type="button"
                  onClick={() => setStepIndex(idx)}
                  title={isVi ? s.titleVi : s.titleEn}
                  aria-label={`Step ${idx + 1}`}
                  className={`h-1.5 rounded-full transition-all cursor-pointer ${
                    isCurrent ? '' : 'bg-white/25'
                  }`}
                  style={{
                    width: isCurrent ? '16px' : '6px',
                    ...(isCurrent ? { backgroundColor: accentColor } : {}),
                  }}
                />
              );
            })}
          </div>

          <div className="flex items-center gap-2 shrink-0">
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
                onClick={() => finishClose(false)}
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
