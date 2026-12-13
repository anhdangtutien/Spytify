import React, { useEffect, useRef, useState } from 'react';
import { Plus } from 'lucide-react';
import { pickLang } from '../../locales/i18n';
import { CommunityPlusMenu } from './CommunityPlusMenu';

interface DmComposerProps {
  isLight: boolean;
  language: string;
  isDmPlusMenuOpen: boolean;
  setIsDmPlusMenuOpen: React.Dispatch<React.SetStateAction<boolean>>;
  dmImageInputRef: React.RefObject<HTMLInputElement | null>;
  dmFileInputRef: React.RefObject<HTMLInputElement | null>;
  handleSelectDmImage: (e: React.ChangeEvent<HTMLInputElement>) => void;
  handleSelectDmFile: (e: React.ChangeEvent<HTMLInputElement>) => void;
  handlePasteDmImage: (e: React.ClipboardEvent<HTMLTextAreaElement>) => void;
  resetKey?: string | number;
  onDraftChange?: (text: string) => void;
  onSend: (text: string) => void;
  onShareAlbum: () => void;
  friendUsername: string;
  autoDeleteMode: boolean;
}

/**
 * DM composer bar: "+" menu, pasted/attached drafts and the enter-to-send
 * textarea. Extracted from CommunityView so the DM layout is reusable.
 */
export const DmComposer: React.FC<DmComposerProps> = ({
  isLight,
  language,
  isDmPlusMenuOpen,
  setIsDmPlusMenuOpen,
  dmImageInputRef,
  dmFileInputRef,
  handleSelectDmImage,
  handleSelectDmFile,
  handlePasteDmImage,
  resetKey,
  onDraftChange,
  onSend,
  onShareAlbum,
  friendUsername,
  autoDeleteMode,
}) => {
  const textareaRef = useRef<HTMLTextAreaElement | null>(null);
  const [value, setValue] = useState('');

  useEffect(() => {
    setValue('');
    onDraftChange?.('');
    if (textareaRef.current) textareaRef.current.style.height = '';
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [resetKey]);

  const submitDraft = () => {
    const text = value;
    onSend(text);
    setValue('');
    onDraftChange?.('');
    if (textareaRef.current) textareaRef.current.style.height = '';
  };

  return (
  <form
    onSubmit={e => {
      e.preventDefault();
      submitDraft();
    }}
    className={`flex items-end gap-1.5 rounded-xl px-2.5 py-1.5 border transition-colors ${
      autoDeleteMode
        ? 'border-amber-500/40 bg-amber-500/[0.06] focus-within:border-amber-400'
        : isLight
          ? 'bg-[#f1f5f9] border-slate-200 focus-within:border-slate-400'
          : 'bg-[#161616] border-white/[0.08] focus-within:border-white/20'
    }`}
  >
    <input ref={dmImageInputRef} type="file" accept="image/*" onChange={handleSelectDmImage} className="hidden" />
    <input ref={dmFileInputRef} type="file" onChange={handleSelectDmFile} className="hidden" />
    <div className="relative shrink-0">
      <button
        type="button"
        onClick={() => setIsDmPlusMenuOpen(v => !v)}
        className={`w-8 h-8 my-0.5 rounded-lg flex items-center justify-center transition-colors cursor-pointer flex-shrink-0 ${
          isDmPlusMenuOpen
            ? isLight
              ? 'bg-slate-200 text-slate-900'
              : 'bg-white/[0.12] text-white'
            : isLight
              ? 'bg-transparent text-slate-500 hover:text-slate-900 hover:bg-slate-200/70'
              : 'bg-transparent text-zinc-400 hover:text-white hover:bg-white/[0.08]'
        }`}
        title={pickLang(language, { vi: 'Đính kèm', en: 'Attach', ja: '添付', zh: '附件', ko: '첨부' })}
      >
        <Plus className={`w-5 h-5 transition-transform duration-150 ${isDmPlusMenuOpen ? 'rotate-45' : ''}`} />
      </button>
      <CommunityPlusMenu
        open={isDmPlusMenuOpen}
        onClose={() => setIsDmPlusMenuOpen(false)}
        language={language}
        variant="dm"
        isLight={isLight}
        onUploadFile={() => {
          setIsDmPlusMenuOpen(false);
          dmFileInputRef.current?.click();
        }}
        onUploadImage={() => {
          setIsDmPlusMenuOpen(false);
          dmImageInputRef.current?.click();
        }}
        onShareAlbum={() => {
          setIsDmPlusMenuOpen(false);
          onShareAlbum();
        }}
      />
    </div>

    <textarea
      ref={textareaRef}
      rows={1}
      value={value}
      onChange={e => {
        setValue(e.target.value);
        onDraftChange?.(e.target.value);
        e.currentTarget.style.height = 'auto';
        e.currentTarget.style.height = `${Math.min(e.currentTarget.scrollHeight, 144)}px`;
      }}
      onKeyDown={e => {
        if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
          e.preventDefault();
          e.currentTarget.style.height = 'auto';
          e.currentTarget.form?.requestSubmit();
        }
      }}
      onPaste={handlePasteDmImage}
      placeholder={
        autoDeleteMode
          ? pickLang(language, {
              vi: `Nhắn tin tự hủy 30s cho @${friendUsername}...`,
              en: `Disappearing 30s message to @${friendUsername}...`,
              ja: `@${friendUsername} への30秒自動消去メッセージ...`,
              zh: `发送 30 秒阅后即焚消息给 @${friendUsername}...`,
              ko: `@${friendUsername}님에게 30초 사라지는 메시지...`,
            })
          : pickLang(language, {
              vi: `Nhắn @${friendUsername}`,
              en: `Message @${friendUsername}`,
              ja: `@${friendUsername} へメッセージ`,
              zh: `发消息给 @${friendUsername}`,
              ko: `@${friendUsername}에게 메시지`,
            })
      }
      className={`flex-1 px-1.5 py-2 text-xs bg-transparent border-0 outline-none font-sans resize-none max-h-36 overflow-y-auto leading-relaxed ${
        autoDeleteMode
          ? 'text-white placeholder-amber-300/60'
          : isLight
            ? 'text-slate-900 placeholder-slate-400'
            : 'text-white placeholder-zinc-500'
      }`}
    />
  </form>
  );
};
