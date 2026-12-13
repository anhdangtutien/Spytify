import React from 'react';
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
  dmTextInputRef: React.RefObject<HTMLTextAreaElement | null>;
  handleSelectDmImage: (e: React.ChangeEvent<HTMLInputElement>) => void;
  handleSelectDmFile: (e: React.ChangeEvent<HTMLInputElement>) => void;
  dmInputText: string;
  setDmInputText: React.Dispatch<React.SetStateAction<string>>;
  handlePasteDmImage: (e: React.ClipboardEvent<HTMLTextAreaElement>) => void;
  onSubmit: (e: React.FormEvent<HTMLFormElement>) => void;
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
  dmTextInputRef,
  handleSelectDmImage,
  handleSelectDmFile,
  dmInputText,
  setDmInputText,
  handlePasteDmImage,
  onSubmit,
  onShareAlbum,
  friendUsername,
  autoDeleteMode,
}) => (
  <form
    onSubmit={onSubmit}
    className={`flex items-center gap-1.5 rounded-xl px-3 py-2 ${isLight ? 'bg-[#ebedef]' : 'bg-[#1e1f22]'}`}
  >
    <input ref={dmImageInputRef} type="file" accept="image/*" onChange={handleSelectDmImage} className="hidden" />
    <input ref={dmFileInputRef} type="file" onChange={handleSelectDmFile} className="hidden" />
    <div className="relative shrink-0">
      <button
        type="button"
        onClick={() => setIsDmPlusMenuOpen(v => !v)}
        className={`p-2 rounded-xl flex items-center justify-center transition-colors cursor-pointer flex-shrink-0 ${
          isDmPlusMenuOpen
            ? isLight
              ? 'bg-slate-200 border-slate-300 text-slate-900'
              : 'bg-white/[0.12] border-white/25 text-white'
            : isLight
              ? 'bg-[#f1f5f9] border-[#cbd5e1] text-[#64748b] hover:text-[#0f172a]'
              : 'bg-[#141414] border-white/[0.08] text-zinc-400 hover:text-white'
        }`}
        title={pickLang(language, { vi: 'Đính kèm', en: 'Attach', ja: '添付', zh: '附件', ko: '첨부' })}
      >
        <Plus className="w-4 h-4" />
      </button>
      <CommunityPlusMenu
        open={isDmPlusMenuOpen}
        onClose={() => setIsDmPlusMenuOpen(false)}
        language={language}
        variant="dm"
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
      ref={dmTextInputRef}
      rows={1}
      value={dmInputText}
      onChange={e => {
        setDmInputText(e.target.value);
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
              vi: `Nhắn tin riêng cho @${friendUsername}...`,
              en: `Message @${friendUsername}...`,
              ja: `@${friendUsername} へメッセージを送信...`,
              zh: `发消息给 @${friendUsername}...`,
              ko: `@${friendUsername}님에게 메시지 보내기...`,
            })
      }
      className={`flex-1 px-3.5 py-2.5 rounded-xl text-xs bg-transparent outline-none transition-colors font-sans resize-none max-h-36 overflow-y-auto leading-relaxed ${
        autoDeleteMode
          ? 'border-amber-500/40 bg-amber-500/[0.05] text-white placeholder-amber-300/60 focus:border-amber-400'
          : isLight
            ? 'bg-slate-100/80 text-slate-900 border-slate-200 placeholder-slate-400 focus:border-slate-400'
            : 'bg-white/[0.04] text-white border-white/[0.08] placeholder-zinc-500 focus:border-white/25'
      }`}
    />
  </form>
);
