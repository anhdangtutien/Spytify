import React from 'react';
import { X, Plus, Check, ChevronRight, Upload, Palette } from 'lucide-react';
import { LanguageCode, pickLang } from '../../locales/i18n';
import { getReadableAccentColor } from '../../utils/trackUtils';
import { SpyJamIcon } from '../Icons';

export interface ServerPresetOption {
  key: string;
  label: string;
  icon: string;
  color: string;
  desc: string;
}

export interface CreateServerModalProps {
  isOpen: boolean;
  isLight: boolean;
  language: LanguageCode;
  themeMode: 'dark' | 'light';
  accentColor: string;
  createServerStep: 1 | 2 | 3;
  setCreateServerStep: (step: 1 | 2 | 3) => void;
  joinServerLinkInput: string;
  setJoinServerLinkInput: (val: string) => void;
  joinServerErrorMsg: string | null;
  setJoinServerErrorMsg: (val: string | null) => void;
  joinServerStatusMsg: string | null;
  serverPresets: ServerPresetOption[];
  newServerPreset: string;
  onSelectPreset: (presetKey: string) => void;
  newServerName: string;
  setNewServerName: (val: string) => void;
  newServerDesc: string;
  setNewServerDesc: (val: string) => void;
  newServerIcon: string;
  setNewServerIcon: (val: string) => void;
  newServerColor: string;
  setNewServerColor: (val: string) => void;
  onUploadServerLogoFile: (e: React.ChangeEvent<HTMLInputElement>, onDone: (dataUrl: string) => void) => void;
  renderServerIconContent: (icon: string, name: string, color: string, sizeClass?: string) => React.ReactNode;
  onJoinServerByLinkForm: (e: React.FormEvent) => void;
  onCreateServer: (e: React.FormEvent) => void;
  onClose: () => void;
}

export const CreateServerModal: React.FC<CreateServerModalProps> = ({
  isOpen,
  isLight,
  language,
  themeMode,
  accentColor,
  createServerStep,
  setCreateServerStep,
  joinServerLinkInput,
  setJoinServerLinkInput,
  joinServerErrorMsg,
  setJoinServerErrorMsg,
  joinServerStatusMsg,
  serverPresets,
  newServerPreset,
  onSelectPreset,
  newServerName,
  setNewServerName,
  newServerDesc,
  setNewServerDesc,
  newServerIcon,
  setNewServerIcon,
  newServerColor,
  setNewServerColor,
  onUploadServerLogoFile,
  renderServerIconContent,
  onJoinServerByLinkForm,
  onCreateServer,
  onClose,
}) => {
  if (!isOpen) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-in fade-in duration-200">
      <div
        className={`w-full max-w-lg rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative border ${
          isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'
        }`}
      >
        <button
          type="button"
          onClick={onClose}
          className={`absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
            isLight ? 'text-slate-400 hover:text-slate-900 hover:bg-slate-100' : 'text-zinc-500 hover:text-white hover:bg-white/[0.06]'
          }`}
        >
          <X className="w-4 h-4" />
        </button>

        <div className="flex items-center gap-3 mb-4 pr-8">
          <div
            className={`w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border ${
              isLight ? 'bg-slate-100 border-slate-200 text-slate-800' : 'bg-white/[0.05] border-white/[0.08] text-white'
            }`}
          >
            <Plus className="w-5 h-5" />
          </div>
          <div>
            <h3
              className={`text-[15px] font-semibold tracking-tight flex items-center gap-2 ${
                isLight ? 'text-slate-900' : 'text-white'
              }`}
            >
              <span>
                {pickLang(language, {
                  vi: 'Tạo Server Spy Jam',
                  en: 'Create Spy Jam Server',
                  ja: 'Spy Jam サーバーを作成',
                  zh: '创建 Spy Jam 服务器',
                  ko: 'Spy Jam 서버 만들기',
                })}
              </span>
              <span
                className={`text-[11px] font-medium px-2 py-0.5 rounded-md border ${
                  isLight ? 'bg-slate-100 text-slate-600 border-slate-200' : 'bg-white/[0.06] text-zinc-300 border-white/[0.08]'
                }`}
              >
                {pickLang(language, {
                  vi: `Bước ${createServerStep}/3`,
                  en: `Step ${createServerStep}/3`,
                  ja: `ステップ ${createServerStep}/3`,
                  zh: `第 ${createServerStep}/3 步`,
                  ko: `${createServerStep}/3 단계`,
                })}
              </span>
            </h3>
            <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
              {createServerStep === 1 &&
                pickLang(language, {
                  vi: 'Chọn phong cách mẫu hoặc dán link mời tham gia',
                  en: 'Choose a template or paste an invite link',
                  ja: 'テンプレートを選択するか招待リンクを貼り付け',
                  zh: '选择模板风格或粘贴邀请链接',
                  ko: '템플릿을 선택하거나 초대 링크를 붙여넣기',
                })}
              {createServerStep === 2 &&
                pickLang(language, {
                  vi: 'Đặt tên máy chủ và chọn biểu tượng / logo',
                  en: 'Name your server and choose an icon / logo',
                  ja: 'サーバー名とアイコン/ロゴを設定',
                  zh: '命名服务器并选择图标 / Logo',
                  ko: '서버 이름과 아이콘/로고 선택',
                })}
              {createServerStep === 3 &&
                pickLang(language, {
                  vi: 'Tùy biến màu theme & xem trước diện mạo',
                  en: 'Customize theme color & preview appearance',
                  ja: 'テーマカラーを調整してプレビュー',
                  zh: '自定义主题色并预览外观',
                  ko: '테마 색상 설정 및 미리보기',
                })}
            </p>
          </div>
        </div>

        <div className="flex items-center gap-1.5 mb-5">
          {[1, 2, 3].map(step => (
            <div
              key={step}
              onClick={() => setCreateServerStep(step as 1 | 2 | 3)}
              className={`h-1 flex-1 rounded-full cursor-pointer transition-colors ${
                createServerStep >= step
                  ? isLight
                    ? 'bg-slate-900'
                    : 'bg-white'
                  : isLight
                  ? 'bg-slate-200'
                  : 'bg-white/10'
              }`}
            />
          ))}
        </div>

        {createServerStep === 1 && (
          <div className="space-y-4">
            <form
              onSubmit={onJoinServerByLinkForm}
              className={`p-3.5 rounded-xl border space-y-2 ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.025] border-white/[0.07]'
              }`}
            >
              <label className={`block text-xs font-medium ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Hoặc tham gia nhanh bằng link mời',
                  en: 'Or join quickly with an invite link',
                  ja: 'または招待リンクで参加',
                  zh: '或通过邀请链接快速加入',
                  ko: '또는 초대 링크로 빠르게 참여',
                })}
              </label>
              <div className="flex items-center gap-2">
                <input
                  type="text"
                  value={joinServerLinkInput}
                  onChange={e => {
                    setJoinServerLinkInput(e.target.value);
                    setJoinServerErrorMsg(null);
                  }}
                  placeholder={pickLang(language, {
                    vi: 'Dán link spytify://station/join/... vào đây',
                    en: 'Paste spytify://station/join/... link here',
                    ja: 'spytify://station/join/... リンクを貼り付け',
                    zh: '在此粘贴 spytify://station/join/... 链接',
                    ko: '여기에 spytify://station/join/... 링크 붙여넣기',
                  })}
                  className={`flex-1 px-3 py-2 rounded-xl text-xs outline-none border transition-colors ${
                    isLight
                      ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                  }`}
                />
                <button
                  type="submit"
                  className={`px-4 py-2 rounded-xl font-semibold text-xs cursor-pointer transition-colors shrink-0 ${
                    isLight
                      ? 'bg-slate-900 hover:bg-slate-800 text-white'
                      : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                  }`}
                >
                  {pickLang(language, {
                    vi: 'Tham gia',
                    en: 'Join',
                    ja: '参加',
                    zh: '加入',
                    ko: '참여',
                  })}
                </button>
              </div>
              {joinServerErrorMsg && <p className="text-[11px] text-red-400">{joinServerErrorMsg}</p>}
              {joinServerStatusMsg && <p className="text-[11px] text-emerald-400">{joinServerStatusMsg}</p>}
            </form>

            <div>
              <label className={`block text-xs font-medium mb-2 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Chọn phong cách trạm sóng mẫu',
                  en: 'Choose server template style',
                  ja: 'サーバーテンプレートを選択',
                  zh: '选择电台模板风格',
                  ko: '서버 템플릿 스타일 선택',
                })}
              </label>
              <div className="grid grid-cols-2 gap-2">
                {serverPresets.map(p => {
                  const isSel = newServerPreset === p.key;
                  return (
                    <button
                      key={p.key}
                      type="button"
                      onClick={() => onSelectPreset(p.key)}
                      className={`p-3 rounded-xl border text-left transition-colors cursor-pointer flex flex-col justify-between ${
                        isSel
                          ? isLight
                            ? 'bg-slate-100 border-slate-900'
                            : 'bg-white/[0.08] border-white/30'
                          : isLight
                          ? 'bg-slate-50 hover:bg-slate-100 border-slate-200'
                          : 'bg-white/[0.025] hover:bg-white/[0.05] border-white/[0.07]'
                      }`}
                    >
                      <div className="flex items-center justify-between mb-1.5">
                        <span className="text-lg">{p.icon}</span>
                        {isSel && (
                          <span
                            className="w-4 h-4 rounded-full text-black flex items-center justify-center"
                            style={{ backgroundColor: p.color }}
                          >
                            <Check className="w-2.5 h-2.5 stroke-[3]" />
                          </span>
                        )}
                      </div>
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>{p.label}</p>
                      <p className={`text-[11px] line-clamp-1 mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {p.desc}
                      </p>
                    </button>
                  );
                })}
              </div>
            </div>

            <div className={`pt-3 flex items-center justify-end gap-2 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <button
                type="button"
                onClick={onClose}
                className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                  isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {pickLang(language, {
                  vi: 'Hủy',
                  en: 'Cancel',
                  ja: 'キャンセル',
                  zh: '取消',
                  ko: '취소',
                })}
              </button>
              <button
                type="button"
                onClick={() => setCreateServerStep(2)}
                className={`px-4 py-2 rounded-xl font-semibold text-xs flex items-center gap-1.5 cursor-pointer transition-colors ${
                  isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                }`}
              >
                <span>
                  {pickLang(language, {
                    vi: 'Tiếp tục',
                    en: 'Continue',
                    ja: '次へ',
                    zh: '继续',
                    ko: '다음',
                  })}
                </span>
                <ChevronRight className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
        )}

        {createServerStep === 2 && (
          <div className="space-y-4 font-sans">
            <div>
              <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Tên máy chủ / Trạm sóng',
                  en: 'Server / Station Name',
                  ja: 'サーバー / 局名',
                  zh: '服务器 / 电台名称',
                  ko: '서버 / 스테이션 이름',
                })}
              </label>
              <input
                type="text"
                required
                value={newServerName}
                onChange={e => setNewServerName(e.target.value)}
                placeholder="Neon Club, Lofi Study Corner..."
                className={`w-full px-3.5 py-2.5 rounded-xl border text-xs outline-none transition-colors ${
                  isLight
                    ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                    : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                }`}
              />
            </div>

            <div>
              <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Mô tả trạm sóng',
                  en: 'Server Description',
                  ja: 'サーバー説明',
                  zh: '服务器简介',
                  ko: '서버 설명',
                })}
              </label>
              <input
                type="text"
                value={newServerDesc}
                onChange={e => setNewServerDesc(e.target.value)}
                placeholder={pickLang(language, {
                  vi: 'Mô tả ngắn về thể loại âm nhạc...',
                  en: 'Short description of music vibe...',
                  ja: '音楽ジャンルの簡単な説明...',
                  zh: '简短描述音乐风格与主题...',
                  ko: '음악 분위기 간단 설명...',
                })}
                className={`w-full px-3.5 py-2.5 rounded-xl border text-xs outline-none transition-colors ${
                  isLight
                    ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                    : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                }`}
              />
            </div>

            <div>
              <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Logo / Biểu tượng Máy Chủ',
                  en: 'Server Logo / Icon',
                  ja: 'サーバーロゴ / アイコン',
                  zh: '服务器图标 / Logo',
                  ko: '서버 로고 / 아이콘',
                })}
              </label>
              <div className="flex items-center gap-2.5 flex-wrap">
                <div
                  className={`w-11 h-11 rounded-xl overflow-hidden flex items-center justify-center font-semibold text-base shrink-0 border ${
                    isLight ? 'bg-slate-100' : 'bg-[#09090c]'
                  }`}
                  style={{
                    borderColor: getReadableAccentColor(newServerColor, themeMode),
                    color: getReadableAccentColor(newServerColor, themeMode),
                  }}
                >
                  {renderServerIconContent(newServerIcon, newServerName || 'Server', newServerColor, 'w-5 h-5')}
                </div>

                <label
                  className={`px-3 py-1.5 rounded-xl border text-xs font-medium cursor-pointer transition-colors flex items-center gap-1.5 ${
                    isLight
                      ? 'bg-slate-100 hover:bg-slate-200 text-slate-800 border-slate-300'
                      : 'bg-white/[0.05] hover:bg-white/[0.1] text-zinc-200 border-white/[0.08]'
                  }`}
                >
                  <Upload className="w-3.5 h-3.5" />
                  <span>
                    {pickLang(language, {
                      vi: 'Tải ảnh Logo',
                      en: 'Upload Logo',
                      ja: 'ロゴをアップロード',
                      zh: '上传 Logo',
                      ko: '로고 업로드',
                    })}
                  </span>
                  <input
                    type="file"
                    accept="image/*"
                    className="hidden"
                    onChange={e => onUploadServerLogoFile(e, dataUrl => setNewServerIcon(dataUrl))}
                  />
                </label>

                <button
                  type="button"
                  onClick={() => setNewServerIcon('spy_logo')}
                  className={`px-2.5 py-1.5 rounded-xl border text-xs font-medium flex items-center gap-1.5 cursor-pointer transition-colors ${
                    newServerIcon === 'spy_logo'
                      ? isLight
                        ? 'bg-slate-900 border-slate-900 text-white'
                        : 'bg-white border-white text-black'
                      : isLight
                      ? 'bg-slate-100 border-slate-300 text-slate-700 hover:text-slate-900'
                      : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:text-white'
                  }`}
                >
                  <SpyJamIcon
                    className="w-3.5 h-3.5"
                    style={{
                      color: newServerIcon === 'spy_logo' ? 'currentColor' : getReadableAccentColor(newServerColor, themeMode),
                      backgroundColor:
                        newServerIcon === 'spy_logo' ? 'currentColor' : getReadableAccentColor(newServerColor, themeMode),
                    }}
                  />
                  <span>Spy Logo</span>
                </button>

                <div className="flex items-center gap-1 flex-wrap">
                  {['⚡', '☕', '🍸', '🎧', '🪩', '🚀', '💎', '🐉', '🔥', '🌸'].map(ico => (
                    <button
                      key={ico}
                      type="button"
                      onClick={() => setNewServerIcon(ico)}
                      className={`w-7 h-7 rounded-lg text-sm flex items-center justify-center cursor-pointer transition-colors border ${
                        newServerIcon === ico
                          ? isLight
                            ? 'bg-slate-200 border-slate-400'
                            : 'bg-white/[0.15] border-white/40'
                          : isLight
                          ? 'bg-slate-50 border-transparent hover:bg-slate-100'
                          : 'bg-white/[0.03] border-transparent hover:bg-white/[0.08]'
                      }`}
                    >
                      {ico}
                    </button>
                  ))}
                </div>
              </div>
            </div>

            <div className={`pt-3 flex items-center justify-between border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <button
                type="button"
                onClick={() => setCreateServerStep(1)}
                className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                  isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {pickLang(language, {
                  vi: 'Quay lại',
                  en: 'Back',
                  ja: '戻る',
                  zh: '返回',
                  ko: '이전',
                })}
              </button>
              <button
                type="button"
                disabled={!newServerName.trim()}
                onClick={() => setCreateServerStep(3)}
                className={`px-4 py-2 rounded-xl font-semibold text-xs flex items-center gap-1.5 cursor-pointer transition-colors disabled:opacity-40 ${
                  isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                }`}
              >
                <span>
                  {pickLang(language, {
                    vi: 'Tiếp tục',
                    en: 'Continue',
                    ja: '次へ',
                    zh: '继续',
                    ko: '다음',
                  })}
                </span>
                <ChevronRight className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
        )}

        {createServerStep === 3 && (
          <form onSubmit={onCreateServer} className="space-y-4 font-sans">
            <div>
              <label className={`block text-xs font-medium mb-2 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Màu chủ đạo',
                  en: 'Theme Color',
                  ja: 'テーマカラー',
                  zh: '主题色',
                  ko: '테마 색상',
                })}
              </label>
              <div className="flex items-center gap-2 flex-wrap">
                {[accentColor, '#00E5FF', '#FF2A55', '#10B981', '#8B5CF6', '#F59E0B', '#FFFFFF']
                  .filter((v, i, a) => a.indexOf(v) === i)
                  .map(clr => (
                    <button
                      key={clr}
                      type="button"
                      onClick={() => setNewServerColor(clr)}
                      className={`w-7 h-7 rounded-full cursor-pointer transition-transform flex items-center justify-center ${
                        newServerColor.toLowerCase() === clr.toLowerCase()
                          ? 'ring-2 ring-white ring-offset-2 ring-offset-[#0e0e12]'
                          : 'opacity-75 hover:opacity-100'
                      }`}
                      style={{ backgroundColor: clr }}
                    >
                      {newServerColor.toLowerCase() === clr.toLowerCase() && (
                        <Check className="w-3.5 h-3.5 text-black stroke-[3]" />
                      )}
                    </button>
                  ))}

                <label
                  className="relative w-7 h-7 rounded-full border border-white/40 flex items-center justify-center cursor-pointer transition-opacity hover:opacity-90"
                  style={{ backgroundColor: newServerColor }}
                >
                  <input
                    type="color"
                    value={newServerColor.startsWith('#') && newServerColor.length === 7 ? newServerColor : accentColor || '#00E5FF'}
                    onChange={e => setNewServerColor(e.target.value)}
                    className="opacity-0 w-0 h-0 absolute pointer-events-none"
                  />
                  <Palette className="w-3.5 h-3.5 text-black" />
                </label>

                <input
                  type="text"
                  value={newServerColor}
                  onChange={e => setNewServerColor(e.target.value)}
                  placeholder="#FF2A55"
                  className={`w-20 px-2.5 py-1 rounded-lg text-xs font-mono border uppercase outline-none transition-colors ${
                    isLight
                      ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white focus:border-white/30'
                  }`}
                />
              </div>
            </div>

            <div>
              <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {pickLang(language, {
                  vi: 'Xem trước máy chủ',
                  en: 'Server Preview',
                  ja: 'サーバープレビュー',
                  zh: '服务器预览',
                  ko: '서버 미리보기',
                })}
              </label>
              <div
                className={`p-3.5 rounded-xl border flex items-center gap-3.5 ${
                  isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.08]'
                }`}
              >
                <div
                  className={`w-12 h-12 rounded-xl overflow-hidden flex items-center justify-center font-semibold text-lg shrink-0 border ${
                    isLight ? 'bg-white' : 'bg-[#09090c]'
                  }`}
                  style={{
                    borderColor: getReadableAccentColor(newServerColor, themeMode),
                    color: getReadableAccentColor(newServerColor, themeMode),
                  }}
                >
                  {renderServerIconContent(newServerIcon, newServerName || 'Server', newServerColor, 'w-6 h-6')}
                </div>
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-2">
                    <h4 className={`font-semibold text-sm truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {newServerName || 'Server Name'}
                    </h4>
                    <span
                      className="text-[10px] font-medium px-1.5 py-0.5 rounded border shrink-0"
                      style={{
                        color: getReadableAccentColor(newServerColor, themeMode),
                        backgroundColor: `${getReadableAccentColor(newServerColor, themeMode)}18`,
                        borderColor: `${getReadableAccentColor(newServerColor, themeMode)}40`,
                      }}
                    >
                      {pickLang(language, {
                        vi: 'Mới',
                        en: 'New',
                        ja: '新規',
                        zh: '新建',
                        ko: '신규',
                      })}
                    </span>
                  </div>
                  <p className={`text-xs line-clamp-1 mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {newServerDesc || 'Spytify community music station'}
                  </p>
                </div>
              </div>
            </div>

            <div className={`pt-3 flex items-center justify-between border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <button
                type="button"
                onClick={() => setCreateServerStep(2)}
                className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                  isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {pickLang(language, {
                  vi: 'Quay lại',
                  en: 'Back',
                  ja: '戻る',
                  zh: '返回',
                  ko: '이전',
                })}
              </button>
              <button
                type="submit"
                className={`px-5 py-2 rounded-xl font-semibold text-xs flex items-center gap-1.5 cursor-pointer transition-colors ${
                  isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                }`}
              >
                <Check className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Tạo máy chủ',
                    en: 'Create Server',
                    ja: 'サーバー作成',
                    zh: '创建服务器',
                    ko: '서버 만들기',
                  })}
                </span>
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
};
