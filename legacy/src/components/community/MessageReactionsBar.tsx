import React from 'react';
import { CornerUpLeft, Plus, X } from 'lucide-react';
import { MessageReplyRef } from '../../types';
import { LanguageCode, pickLang } from '../../locales/i18n';

export const QUICK_REACTION_EMOJIS = ['❤️', '🔥', '😂', '👏', '🎵', '😮'] as const;

interface ReplyQuotePreviewProps {
  replyTo: MessageReplyRef;
  isLight: boolean;
  accentColor: string;
  onJumpToMessage?: (messageId: string) => void;
  language?: LanguageCode;
}

export const ReplyQuotePreview: React.FC<ReplyQuotePreviewProps> = ({
  replyTo,
  isLight,
  accentColor,
  onJumpToMessage,
  language = 'vi',
}) => {
  const previewText =
    replyTo.content_preview?.trim() ||
    (replyTo.has_album
      ? pickLang(language, {
          vi: '📀 Đã chia sẻ album',
          en: '📀 Shared an album',
          ja: '📀 アルバムを共有',
          zh: '📀 分享了专辑',
          ko: '📀 앨범을 공유함',
        })
      : replyTo.has_image
      ? pickLang(language, {
          vi: '🖼️ Đã gửi hình ảnh',
          en: '🖼️ Sent an image',
          ja: '🖼️ 画像を送信',
          zh: '🖼️ 发送了图片',
          ko: '🖼️ 이미지를 보냄',
        })
      : replyTo.has_file
      ? pickLang(language, {
          vi: '📎 Đã gửi tệp đính kèm',
          en: '📎 Sent a file',
          ja: '📎 ファイルを送信',
          zh: '📎 发送了文件',
          ko: '📎 파일을 보냄',
        })
      : '...');

  return (
    <button
      type="button"
      onClick={() => onJumpToMessage?.(replyTo.id)}
      className={`mb-1 w-full max-w-md flex items-center gap-1.5 text-left px-2 py-1 rounded-lg border-l-2 text-[11px] transition-colors cursor-pointer ${
        isLight
          ? 'bg-slate-100/90 hover:bg-slate-200/80 text-slate-600'
          : 'bg-white/[0.04] hover:bg-white/[0.08] text-zinc-400'
      }`}
      style={{ borderLeftColor: accentColor }}
    >
      <CornerUpLeft className="w-3 h-3 shrink-0 opacity-70" />
      <span className={`font-semibold shrink-0 ${isLight ? 'text-slate-800' : 'text-zinc-200'}`}>
        {replyTo.display_name}
      </span>
      <span className="truncate opacity-85">{previewText}</span>
    </button>
  );
};

interface ReplyComposerBannerProps {
  replyTo: MessageReplyRef;
  onCancel: () => void;
  isLight: boolean;
  accentColor: string;
  language?: LanguageCode;
}

export const ReplyComposerBanner: React.FC<ReplyComposerBannerProps> = ({
  replyTo,
  onCancel,
  isLight,
  accentColor,
  language = 'vi',
}) => {
  return (
    <div
      className={`mb-2 px-3 py-1.5 rounded-xl border flex items-center justify-between gap-2 text-xs ${
        isLight
          ? 'bg-slate-100 border-slate-200 text-slate-700'
          : 'bg-white/[0.05] border-white/10 text-zinc-300'
      }`}
    >
      <div className="min-w-0 flex items-center gap-2">
        <CornerUpLeft className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
        <span className="opacity-70 shrink-0">
          {pickLang(language, {
            vi: 'Đang trả lời',
            en: 'Replying to',
            ja: '返信先:',
            zh: '回复',
            ko: '답장 대상:',
          })}
        </span>
        <span className="font-semibold shrink-0">{replyTo.display_name}</span>
        {replyTo.content_preview && (
          <span className="truncate opacity-70">{replyTo.content_preview}</span>
        )}
      </div>
      <button
        type="button"
        onClick={onCancel}
        aria-label={pickLang(language, {
          vi: 'Hủy trả lời',
          en: 'Cancel reply',
          ja: '返信をキャンセル',
          zh: '取消回复',
          ko: '답장 취소',
        })}
        className={`p-1 rounded-md cursor-pointer shrink-0 ${
          isLight ? 'hover:bg-slate-200 text-slate-500' : 'hover:bg-white/10 text-zinc-400'
        }`}
      >
        <X className="w-3.5 h-3.5" />
      </button>
    </div>
  );
};

interface MessageReactionsBarProps {
  reactions?: Record<string, string[]>;
  currentUserId?: string;
  onToggleReaction: (emoji: string) => void;
  isPickerOpen?: boolean;
  onTogglePicker?: () => void;
  isLight: boolean;
  accentColor: string;
  language?: LanguageCode;
}

export const MessageReactionsBar: React.FC<MessageReactionsBarProps> = ({
  reactions,
  currentUserId,
  onToggleReaction,
  isPickerOpen = false,
  onTogglePicker,
  isLight,
  accentColor,
  language = 'vi',
}) => {
  const entries = reactions
    ? Object.entries(reactions).filter(([, users]) => Array.isArray(users) && users.length > 0)
    : [];

  if (entries.length === 0 && !isPickerOpen) return null;

  return (
    <div className="mt-1.5 flex flex-wrap items-center gap-1 relative">
      {entries.map(([emoji, users]) => {
        const hasReacted = Boolean(currentUserId && users.includes(currentUserId));
        return (
          <button
            key={emoji}
            type="button"
            onClick={() => onToggleReaction(emoji)}
            className={`px-2 py-0.5 rounded-full text-[11px] font-medium flex items-center gap-1 border transition-all cursor-pointer ${
              hasReacted
                ? isLight
                  ? 'bg-slate-900/10 text-slate-900'
                  : 'bg-white/15 text-white'
                : isLight
                ? 'bg-slate-100 border-slate-200 text-slate-700 hover:bg-slate-200'
                : 'bg-white/[0.05] border-white/10 text-zinc-300 hover:bg-white/10'
            }`}
            style={hasReacted ? { borderColor: accentColor } : undefined}
          >
            <span>{emoji}</span>
            <span className="tabular-nums text-[10px]">{users.length}</span>
          </button>
        );
      })}

      {entries.length > 0 && onTogglePicker && (
        <button
          type="button"
          onClick={onTogglePicker}
          title={pickLang(language, {
            vi: 'Thêm cảm xúc',
            en: 'Add reaction',
            ja: 'リアクションを追加',
            zh: '添加表情回应',
            ko: '반응 추가',
          })}
          className={`w-6 h-5 rounded-full border flex items-center justify-center transition-colors cursor-pointer ${
            isLight
              ? 'bg-slate-100 border-slate-200 text-slate-500 hover:text-slate-900'
              : 'bg-white/[0.04] border-white/10 text-zinc-400 hover:text-white'
          }`}
        >
          <Plus className="w-3 h-3" />
        </button>
      )}

      {isPickerOpen && (
        <div
          className={`mt-1 px-2 py-1 rounded-full border shadow-xl flex items-center gap-1 z-30 ${
            isLight
              ? 'bg-white border-slate-200'
              : 'bg-[#14171f] border-white/15'
          }`}
        >
          {QUICK_REACTION_EMOJIS.map(emoji => {
            const active = Boolean(
              currentUserId && reactions?.[emoji]?.includes(currentUserId)
            );
            return (
              <button
                key={emoji}
                type="button"
                onClick={() => onToggleReaction(emoji)}
                className={`w-7 h-7 rounded-full text-sm flex items-center justify-center transition-transform hover:scale-125 cursor-pointer ${
                  active ? (isLight ? 'bg-slate-200' : 'bg-white/15') : ''
                }`}
              >
                {emoji}
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
};
