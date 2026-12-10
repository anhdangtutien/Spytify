import React, { useEffect } from 'react';
import { createPortal } from 'react-dom';
import {
  AlertCircle,
  AlertTriangle,
  CheckCircle2,
  Clock,
  Info,
  X,
} from 'lucide-react';
import { LanguageCode, pickLang } from '../locales/i18n';
import { getContrastTextColor } from '../utils/trackUtils';

export type FeatureNoticeTone = 'coming_soon' | 'info' | 'success' | 'warning' | 'error';

export interface FeatureNoticeState {
  title?: string;
  message: string;
  tone?: FeatureNoticeTone;
  badge?: string;
  hint?: string;
  onConfirm?: () => void;
}

interface FeatureNoticeModalProps {
  notice: FeatureNoticeState | null;
  onClose: () => void;
  accentColor: string;
  themeMode?: 'dark' | 'light';
  language: LanguageCode;
}

export const FeatureNoticeModal: React.FC<FeatureNoticeModalProps> = ({
  notice,
  onClose,
  accentColor,
  themeMode = 'dark',
  language,
}) => {
  const isLight = themeMode === 'light';
  const tone: FeatureNoticeTone = notice?.tone || 'coming_soon';

  const handleDismiss = () => {
    const confirmCb = notice?.onConfirm;
    onClose();
    if (confirmCb) confirmCb();
  };

  useEffect(() => {
    if (!notice) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || e.key === 'Enter') {
        e.preventDefault();
        handleDismiss();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  });

  if (!notice) return null;

  const badgeText =
    notice.badge ||
    (tone === 'coming_soon'
      ? pickLang(language, {
          vi: 'CHƯA HỖ TRỢ • SẮP RA MẮT',
          en: 'COMING SOON',
          ja: '近日対応予定',
          zh: '暂未支持 • 即将推出',
          ko: '미지원 • 출시 예정',
        })
      : tone === 'success'
      ? pickLang(language, {
          vi: 'HOÀN TẤT',
          en: 'SUCCESS',
          ja: '完了',
          zh: '已完成',
          ko: '완료',
        })
      : tone === 'warning'
      ? pickLang(language, {
          vi: 'LƯU Ý',
          en: 'NOTICE',
          ja: 'ご注意',
          zh: '提示',
          ko: '안내',
        })
      : tone === 'error'
      ? pickLang(language, {
          vi: 'THÔNG BÁO LỖI',
          en: 'ERROR',
          ja: 'エラー',
          zh: '错误提示',
          ko: '오류 안내',
        })
      : pickLang(language, {
          vi: 'THÔNG TIN',
          en: 'INFORMATION',
          ja: 'お知らせ',
          zh: '信息提示',
          ko: '정보',
        }));

  const titleText =
    notice.title ||
    (tone === 'coming_soon'
      ? pickLang(language, {
          vi: 'Chức năng chưa được hỗ trợ',
          en: 'Feature Not Supported Yet',
          ja: '未対応の機能',
          zh: '暂不支持此功能',
          ko: '아직 지원되지 않는 기능',
        })
      : tone === 'success'
      ? pickLang(language, {
          vi: 'Thao tác thành công',
          en: 'Action Completed',
          ja: '操作が完了しました',
          zh: '操作成功',
          ko: '작업 완료',
        })
      : tone === 'warning'
      ? pickLang(language, {
          vi: 'Không thể thực hiện',
          en: 'Action Required',
          ja: '確認が必要です',
          zh: '请注意',
          ko: '확인이 필요합니다',
        })
      : tone === 'error'
      ? pickLang(language, {
          vi: 'Đã xảy ra sự cố',
          en: 'Something Went Wrong',
          ja: '問題が発生しました',
          zh: '发生错误',
          ko: '문제가 발생했습니다',
        })
      : pickLang(language, {
          vi: 'Thông báo từ Spytify',
          en: 'Notice from Spytify',
          ja: 'Spytify からのお知らせ',
          zh: '来自 Spytify 的通知',
          ko: 'Spytify 알림',
        }));

  const hintText =
    notice.hint !== undefined
      ? notice.hint
      : tone === 'coming_soon'
      ? pickLang(language, {
          vi: 'Đội ngũ Spytify đang hoàn thiện tính năng này cho các bản cập nhật sắp tới.',
          en: 'The Spytify team is building this feature for an upcoming update.',
          ja: 'Spytifyチームは今後のアップデートに向けてこの機能を開発中です。',
          zh: 'Spytify 团队正在为后续更新开发完善此功能。',
          ko: 'Spytify 팀이 향후 업데이트를 위해 이 기능을 준비 중입니다.',
        })
      : '';

  const okLabel = pickLang(language, {
    vi: 'Đã hiểu',
    en: 'Got it',
    ja: '了解',
    zh: '知道了',
    ko: '확인',
  });

  const toneAccent =
    tone === 'success'
      ? '#10b981'
      : tone === 'warning'
      ? '#f59e0b'
      : tone === 'error'
      ? '#f43f5e'
      : accentColor;

  const renderToneIcon = () => {
    const iconCls = 'w-5 h-5';
    switch (tone) {
      case 'success':
        return <CheckCircle2 className={iconCls} style={{ color: toneAccent }} />;
      case 'warning':
        return <AlertTriangle className={iconCls} style={{ color: toneAccent }} />;
      case 'error':
        return <AlertCircle className={iconCls} style={{ color: toneAccent }} />;
      case 'info':
        return <Info className={iconCls} style={{ color: toneAccent }} />;
      case 'coming_soon':
      default:
        return <Clock className={iconCls} style={{ color: toneAccent }} />;
    }
  };

  return createPortal(
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="spytify-feature-notice-title"
      onClick={handleDismiss}
      className="fixed inset-0 z-[9999] flex items-center justify-center p-4 bg-black/70 backdrop-blur-sm animate-in fade-in duration-150 select-none"
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className={`relative w-full max-w-md rounded-2xl overflow-hidden transition-all animate-in zoom-in-95 duration-150 ${
          isLight
            ? 'bg-white/95 backdrop-blur-2xl border border-slate-900/10 shadow-2xl text-slate-900'
            : 'bg-[#0b0b10]/92 backdrop-blur-2xl border border-white/[0.1] shadow-[0_24px_64px_rgba(0,0,0,0.75)] text-white'
        }`}
      >
        {/* Subtle Top Obsidian Glow Hairline */}
        <div
          className="h-0.5 w-full opacity-80"
          style={{
            background: `linear-gradient(90deg, transparent 0%, ${toneAccent} 50%, transparent 100%)`,
          }}
        />

        <div className="p-5 sm:p-6 space-y-4">
          {/* Header: Tone Icon + Badge + Close Button */}
          <div className="flex items-start justify-between gap-3">
            <div className="flex items-center gap-3 min-w-0">
              <div
                className="w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border"
                style={{
                  backgroundColor: `${toneAccent}18`,
                  borderColor: `${toneAccent}35`,
                }}
              >
                {renderToneIcon()}
              </div>
              <div className="min-w-0">
                <span
                  className="inline-block text-[10px] font-mono font-bold uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border mb-1"
                  style={{
                    color: toneAccent,
                    backgroundColor: `${toneAccent}14`,
                    borderColor: `${toneAccent}30`,
                  }}
                >
                  {badgeText}
                </span>
                <h3
                  id="spytify-feature-notice-title"
                  className={`text-base font-bold tracking-tight leading-snug ${
                    isLight ? 'text-slate-900' : 'text-white'
                  }`}
                >
                  {titleText}
                </h3>
              </div>
            </div>

            <button
              type="button"
              onClick={handleDismiss}
              aria-label={okLabel}
              className={`p-1.5 rounded-lg transition-colors cursor-pointer shrink-0 ${
                isLight
                  ? 'text-slate-400 hover:text-slate-800 hover:bg-slate-900/5'
                  : 'text-zinc-400 hover:text-white hover:bg-white/[0.08]'
              }`}
            >
              <X className="w-4 h-4" />
            </button>
          </div>

          {/* Message Body */}
          <p
            className={`text-sm leading-relaxed ${
              isLight ? 'text-slate-700' : 'text-zinc-200'
            }`}
          >
            {notice.message}
          </p>

          {/* Optional Coming-Soon / Context Hint */}
          {hintText && (
            <div
              className={`rounded-xl px-3.5 py-2.5 text-xs leading-relaxed border ${
                isLight
                  ? 'bg-slate-900/[0.04] border-slate-900/[0.08] text-slate-600'
                  : 'bg-white/[0.04] border-white/[0.07] text-zinc-400'
              }`}
            >
              {hintText}
            </div>
          )}

          {/* Footer Action */}
          <div className="flex items-center justify-end pt-1">
            <button
              type="button"
              onClick={handleDismiss}
              style={{
                backgroundColor: accentColor,
                color: getContrastTextColor(accentColor),
              }}
              className="px-5 py-2 rounded-xl text-xs sm:text-sm font-bold shadow-lg hover:opacity-90 active:scale-95 transition-all cursor-pointer"
            >
              {okLabel}
            </button>
          </div>
        </div>
      </div>
    </div>,
    document.body
  );
};
